"""The songs in the music folder: their tags (read with ffprobe, kept in a cache), covers and groups."""

import asyncio
import hashlib
import json
import os
from pathlib import Path
import re
import urllib.request

from names import artist_key, file_video_id, fold, match_score, same_song, shown_title, title_key, video_id
from storage import read_json, write_json

SOUNDS = {".mp3", ".m4a", ".aac", ".opus", ".ogg", ".oga", ".flac", ".wav", ".aiff", ".wma", ".mka", ".webm"}
WORKERS = min(6, os.cpu_count() or 2)
VERSION = 1


def read_tags(path, probe):
    """A song from ffprobe's output."""
    tags = {}
    for part in (*(stream for stream in probe.get("streams") or [] if stream.get("codec_type") == "audio"), probe.get("format") or {}):
        tags.update({key.lower(): str(value).strip() for key, value in (part.get("tags") or {}).items()})
    try:
        duration = round(float((probe.get("format") or {}).get("duration") or 0), 1)
    except ValueError:
        duration = 0
    return {
        "title": shown_title(tags.get("title") or path.stem),
        "artist": tags.get("artist") or tags.get("album_artist") or "",
        "album": tags.get("album") or "",
        "duration": duration,
        # Descriptions have links to other videos, so a comment only counts when it is nothing but the link
        "video": video_id(tags.get("purl")) or video_id(tags.get("comment")) or file_video_id(path.name),
        "cover": any(stream.get("codec_type") == "video" for stream in probe.get("streams") or []),
    }


async def run(*command, timeout=30):
    """A program's output, None if it failed."""
    process = await asyncio.create_subprocess_exec(*command, stdin=asyncio.subprocess.DEVNULL,
                                                   stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
    try:
        output, _ = await asyncio.wait_for(process.communicate(), timeout)
    except asyncio.TimeoutError:
        process.kill()
        await process.wait()
        return None
    return output if process.returncode == 0 else None


class Library:
    def __init__(self, folder, cache):
        self.folder = Path(folder)
        self.cache = Path(cache)
        self.tracks = {}  # id → song
        self.videos = {}  # video → id of the best file
        self.titles = {}  # title key → ids
        self.scanning = False
        self.done = self.total = 0
        self._slots = asyncio.Semaphore(WORKERS)
        self._covers = {}  # id → running extraction
        saved = read_json(self.cache / "library.json", {})
        if saved.get("version") == VERSION and saved.get("folder") == str(self.folder):
            self._use(saved["tracks"])

    def _use(self, tracks):
        self.tracks = {track["id"]: track for track in tracks}
        self.videos, self.titles = {}, {}
        for track in sorted(tracks, key=lambda track: -track["size"]):  # Of two copies, the better one
            if track["video"]:
                self.videos.setdefault(track["video"], track["id"])
            self.titles.setdefault(title_key(track["title"]), []).append(track["id"])

    def files(self):
        """Every sound file below the folder, except in hidden folders."""
        found = {}
        for directory, folders, names in os.walk(self.folder):
            folders[:] = sorted(name for name in folders if not name.startswith("."))
            for name in names:
                if name.startswith(".") or Path(name).suffix.lower() not in SOUNDS:
                    continue
                path = Path(directory, name)
                try:
                    status = path.stat()
                    relative = str(path.relative_to(self.folder))
                    relative.encode()
                except (OSError, UnicodeEncodeError):
                    continue
                found["f:" + relative] = (path, status.st_mtime_ns, status.st_size)
        return found

    async def scan(self, progress=lambda: None):
        """Looks for new, changed and deleted files. Returns whether there were any."""
        if self.scanning:
            return False
        self.scanning = True
        try:
            files = await asyncio.to_thread(self.files)
            kept = [self.tracks[key] for key, (_, mtime, size) in files.items()
                    if key in self.tracks and (self.tracks[key]["mtime"], self.tracks[key]["size"]) == (mtime, size)]
            known = {track["id"] for track in kept}
            new = [key for key in files if key not in known]
            if not new and len(kept) == len(self.tracks):
                return False
            self.done, self.total = 0, len(new)
            progress()

            async def read(key):
                path, mtime, size = files[key]
                async with self._slots:
                    output = await run("ffprobe", "-v", "error", "-print_format", "json", "-show_entries",
                                       "format=duration:format_tags:stream=codec_type:stream_tags", "--", str(path))
                self.done += 1
                if self.done % 50 == 0:
                    progress()
                try:
                    tags = read_tags(path, json.loads(output or ""))
                except ValueError:  # Not readable, but it may still play
                    tags = read_tags(path, {})
                folder = str(path.parent.relative_to(self.folder))
                return {"id": key, "source": "local", "path": str(path), "folder": "" if folder == "." else folder,
                        "mtime": mtime, "size": size, **tags}

            tracks = [*kept, *await asyncio.gather(*map(read, new))]
            self._use(tracks)
            await asyncio.to_thread(write_json, self.cache / "library.json",
                                    {"version": VERSION, "folder": str(self.folder), "tracks": tracks})
            return True
        finally:
            self.scanning = False

    def copy_of(self, track):
        """The file of a YouTube song, by its video or else by its names and length."""
        key = self.videos.get(track.get("video"))
        if not key:
            key = next((other for other in self.titles.get(title_key(track["title"]), [])
                        if track["duration"] and same_song(track, self.tracks[other])), None)
        return self.tracks.get(key)

    def unique(self, tracks):
        """Without further copies of the same song."""
        seen, result = {}, []
        for track in tracks:
            lengths = seen.setdefault((title_key(track["title"]), artist_key(track["artist"])), [])
            if all(abs(track["duration"] - length) > 3 for length in lengths):
                lengths.append(track["duration"])
                result.append(track)
        return result

    def groups(self, by):
        """The songs by folder, artist or title, as [{"name", "tracks"}]."""
        def order(track):
            return fold(track["title"]), fold(track["artist"])
        if by == "title":
            return [{"name": "", "tracks": self.unique(sorted(self.tracks.values(), key=order))}]
        tracks = self.tracks.values() if by == "folder" else self.unique(self.tracks.values())
        groups = {}
        for track in tracks:
            name = track["folder"] if by == "folder" else track["artist"]
            group = groups.setdefault(name if by == "folder" else fold(name), {"name": name, "tracks": []})
            group["tracks"].append(track)
        for group in groups.values():
            group["tracks"].sort(key=order)
        return sorted(groups.values(), key=lambda group: fold(group["name"]))

    def search(self, terms, limit=200):
        found = [(match_score(track, terms), track) for track in self.tracks.values()]
        found = sorted((pair for pair in found if pair[0]), key=lambda pair: (-pair[0], fold(pair[1]["title"]), pair[1]["id"]))
        return self.unique(track for _, track in found)[:limit]

    async def cover(self, track):
        """The path of a song's cover as a square, "" without one."""
        if not track["cover"]:
            return ""
        name = hashlib.sha256(f"{track['path']}\0{track['mtime']}\0 640".encode()).hexdigest()[:32]
        target = self.cache / "covers" / f"{name}.jpg"
        if target.exists():
            return str(target)
        if name not in self._covers:
            self._covers[name] = asyncio.ensure_future(self._extract(track, target))
            self._covers[name].add_done_callback(lambda _: self._covers.pop(name, None))
        return await asyncio.shield(self._covers[name])

    async def _extract(self, track, target):
        target.parent.mkdir(parents=True, exist_ok=True)
        temporary = target.with_name(f".{target.name}")
        async with self._slots:
            output = await run("ffmpeg", "-v", "error", "-y", "-i", track["path"], "-an", "-frames:v", "1", "-vf",
                               "crop=min(iw\\,ih):min(iw\\,ih),scale=640:640", "-q:v", "3", "-f", "mjpeg", str(temporary))
        if output is None or not temporary.exists():
            temporary.unlink(missing_ok=True)
            return ""
        temporary.replace(target)
        return str(target)

    async def remote_cover(self, url):
        """Downloads and caches a remote thumbnail so QML ColorQuantizer can read it locally."""
        if not url or not url.startswith(("https://", "http://")):
            return ""
        sized = re.sub(r"=w\d+-h\d+", "=w640-h640", url)
        name = "u_" + hashlib.sha256(sized.encode()).hexdigest()[:32]
        target = self.cache / "covers" / f"{name}.jpg"
        if target.exists():
            return str(target)
        if name not in self._covers:
            self._covers[name] = asyncio.ensure_future(self._download_cover(sized, target))
            self._covers[name].add_done_callback(lambda _: self._covers.pop(name, None))
        return await asyncio.shield(self._covers[name])

    async def _download_cover(self, url, target):
        target.parent.mkdir(parents=True, exist_ok=True)
        temporary = target.with_name(f".{target.name}")

        def fetch():
            request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(request, timeout=10) as response:
                data = response.read(5 * 1024 * 1024)
            if not data:
                return False
            temporary.write_bytes(data)
            return True

        try:
            async with self._slots:
                ok = await asyncio.to_thread(fetch)
        except Exception:
            ok = False
        if not ok or not temporary.exists():
            temporary.unlink(missing_ok=True)
            return ""
        temporary.replace(target)
        return str(target)
