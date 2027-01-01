"""Synced lyrics via LRCLIB, strictly opt-in and cached locally."""

import asyncio
import hashlib
import json
from pathlib import Path
import re
import urllib.error
import urllib.parse
import urllib.request

from storage import read_json, write_json

API = "https://lrclib.net/api"
USER_AGENT = "bogoShell-Music/1.0 (+https://github.com/bogoshell)"
STAMP = re.compile(r"\[(\d+):(\d+(?:\.\d+)?)\]")


def parse_lrc(text):
    """Parses LRC '[mm:ss.xx] line' into sorted [{'time': seconds, 'text': str}]."""
    if not text:
        return []
    lines = []
    for raw in text.splitlines():
        stamps = list(STAMP.finditer(raw))
        if not stamps:
            continue
        lyric = STAMP.sub("", raw).strip()
        for match in stamps:
            minutes = int(match.group(1))
            seconds = float(match.group(2))
            lines.append({"time": round(minutes * 60 + seconds, 2), "text": lyric})
    lines.sort(key=lambda item: item["time"])
    return lines


def _fetch_json(url, timeout=8):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return json.loads(response.read(2 * 1024 * 1024).decode("utf-8", errors="replace"))
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise


def _query_lrclib(title, artist, album, duration):
    params = {"track_name": title, "artist_name": artist}
    if album:
        params["album_name"] = album
    if duration and duration > 0:
        params["duration"] = str(int(round(duration)))
    data = _fetch_json(f"{API}/get?{urllib.parse.urlencode(params)}")
    if isinstance(data, dict) and (data.get("syncedLyrics") or data.get("plainLyrics") or data.get("instrumental")):
        return data
    # Fallback search if exact match missed
    search_params = {"track_name": title}
    if artist:
        search_params["artist_name"] = artist
    items = _fetch_json(f"{API}/search?{urllib.parse.urlencode(search_params)}")
    if not isinstance(items, list) or not items:
        return None
    best = None
    best_score = -1
    for item in items:
        if not isinstance(item, dict):
            continue
        if not (item.get("syncedLyrics") or item.get("plainLyrics") or item.get("instrumental")):
            continue
        score = 2 if item.get("syncedLyrics") else 1
        item_dur = item.get("duration") or 0
        if duration and item_dur:
            diff = abs(item_dur - duration)
            if diff <= 3:
                score += 3
            elif diff <= 10:
                score += 1
            elif diff > 30:
                score -= 2
        if score > best_score:
            best_score = score
            best = item
    return best


class Lyrics:
    def __init__(self, cache_dir, fetcher=None):
        self.folder = Path(cache_dir) / "lyrics"
        self.fetcher = fetcher or _query_lrclib
        self._inflight = {}

    def _cache_key(self, track):
        raw = "\0".join((
            (track.get("title") or "").strip().lower(),
            (track.get("artist") or "").strip().lower(),
            (track.get("album") or "").strip().lower(),
            str(int(round(track.get("duration") or 0))),
        ))
        return hashlib.sha256(raw.encode()).hexdigest()[:32]

    async def get(self, track):
        title = (track.get("title") or "").strip()
        artist = (track.get("artist") or "").strip()
        album = (track.get("album") or "").strip()
        duration = float(track.get("duration") or 0)
        if not title:
            return {"status": "not_found", "synced": [], "plain": "", "error": ""}
        key = self._cache_key(track)
        target = self.folder / f"{key}.json"
        cached = read_json(target, {})
        if cached.get("status") in ("ok", "instrumental", "not_found"):
            return cached
        if key not in self._inflight:
            self._inflight[key] = asyncio.ensure_future(self._load(title, artist, album, duration, target))
            self._inflight[key].add_done_callback(lambda _: self._inflight.pop(key, None))
        return await asyncio.shield(self._inflight[key])

    async def _load(self, title, artist, album, duration, target):
        try:
            data = await asyncio.to_thread(self.fetcher, title, artist, album, duration)
        except Exception:
            return {"status": "error", "synced": [], "plain": "", "error": "Could not reach lrclib.net"}
        if not data:
            result = {"status": "not_found", "synced": [], "plain": "", "error": ""}
        elif data.get("instrumental"):
            result = {"status": "instrumental", "synced": [], "plain": "", "error": ""}
        else:
            synced = parse_lrc(data.get("syncedLyrics") or "")
            plain = (data.get("plainLyrics") or "").strip()
            if synced or plain:
                result = {"status": "ok", "synced": synced, "plain": plain, "error": ""}
            else:
                result = {"status": "not_found", "synced": [], "plain": "", "error": ""}
        write_json(target, result)
        return result
