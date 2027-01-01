"""LRU disk cache for streamed online songs (stored under XDG_CACHE_HOME, separate from ~/Music)."""

import asyncio
import os
from pathlib import Path
import re
import time
import uuid

from names import fold, match_score
from storage import read_json, write_json

DEFAULT_MAX_BYTES = 1024 * 1024 * 1024  # 1 GiB
MIN_BYTES = 4096


async def probe_duration(path):
    """Returns duration in seconds via ffprobe, or None if unreadable."""
    try:
        process = await asyncio.create_subprocess_exec(
            "ffprobe", "-v", "error", "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1", str(path),
            stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
        output, _ = await asyncio.wait_for(process.communicate(), 8)
    except (OSError, asyncio.TimeoutError):
        return None
    if process.returncode != 0:
        return None
    try:
        value = float(output.decode().strip())
        return value if value > 0 else None
    except ValueError:
        return None


class TrackCache:
    def __init__(self, cache_dir, max_bytes=None):
        self.folder = Path(cache_dir) / "tracks"
        self.index_file = self.folder / "index.json"
        if max_bytes is None:
            raw = os.environ.get("MUSICD_CACHE_BYTES")
            max_bytes = int(raw) if raw and raw.isdigit() else DEFAULT_MAX_BYTES
        self.max_bytes = max_bytes
        self.entries = {}  # video -> metadata dict
        self._load()

    def _load(self):
        self.folder.mkdir(parents=True, exist_ok=True)
        for stale in self.folder.glob(".*.part.mkv"):
            stale.unlink(missing_ok=True)
        saved = read_json(self.index_file, {})
        if not isinstance(saved, dict):
            saved = {}
        cleaned = {}
        changed = False
        for video, item in saved.items():
            if not isinstance(item, dict) or not item.get("file"):
                changed = True
                continue
            target = self.folder / item["file"]
            if target.exists() and target.stat().st_size >= MIN_BYTES:
                item["size"] = target.stat().st_size
                cleaned[video] = item
            else:
                changed = True
        self.entries = cleaned
        if changed:
            self._save()

    def _save(self):
        write_json(self.index_file, self.entries)

    def has(self, video):
        if not video:
            return False
        item = self.entries.get(video)
        return bool(item and (self.folder / item["file"]).exists())

    def path_of(self, video, touch=False):
        if not video:
            return None
        item = self.entries.get(video)
        if not item:
            return None
        target = self.folder / item["file"]
        if not target.exists():
            del self.entries[video]
            self._save()
            return None
        if touch:
            item["played_at"] = time.time()
            self._save()
        return str(target)

    def staging_path(self, video):
        self.folder.mkdir(parents=True, exist_ok=True)
        return self.folder / f".{video}.{uuid.uuid4().hex[:8]}.part.mkv"

    def by_id(self, key):
        if key.startswith("y:"):
            return self.entries.get(key[2:])
        return None

    def total_bytes(self):
        return sum(item.get("size", 0) for item in self.entries.values())

    def tracks(self):
        ordered = sorted(self.entries.values(), key=lambda item: -item.get("played_at", 0))
        return [item for item in ordered if (self.folder / item["file"]).exists()]

    def search(self, terms, limit=100):
        found = [(match_score(track, terms), track) for track in self.tracks()]
        found = sorted((pair for pair in found if pair[0]), key=lambda pair: (-pair[0], -pair[1].get("played_at", 0)))
        return [track for _, track in found[:limit]]

    def _prune(self, keep=()):
        if self.total_bytes() <= self.max_bytes:
            return
        keep_set = set(keep)
        oldest = sorted(self.entries.items(), key=lambda pair: pair[1].get("played_at", 0))
        for video, item in oldest:
            if self.total_bytes() <= self.max_bytes:
                break
            if video in keep_set:
                continue
            (self.folder / item["file"]).unlink(missing_ok=True)
            del self.entries[video]

    async def commit(self, track, temp_path, played_to_eof=False, keep_video=""):
        temp = Path(temp_path)
        video = track.get("video")
        if not video or not temp.exists():
            temp.unlink(missing_ok=True)
            return False
        try:
            size = temp.stat().st_size
        except OSError:
            return False
        if size < MIN_BYTES:
            temp.unlink(missing_ok=True)
            return False
        expected = track.get("duration") or 0
        if not played_to_eof and expected > 10:
            actual = await probe_duration(temp)
            if actual is None or actual < expected - 2.5:
                temp.unlink(missing_ok=True)
                return False
        filename = f"{video}.mkv"
        target = self.folder / filename
        try:
            temp.replace(target)
        except OSError:
            temp.unlink(missing_ok=True)
            return False
        self.entries[video] = {
            "id": track.get("id") or f"y:{video}",
            "source": "ytm",
            "video": video,
            "title": track.get("title") or video,
            "artist": track.get("artist") or "",
            "album": track.get("album") or "",
            "duration": expected,
            "thumb": track.get("thumb") or "",
            "file": filename,
            "size": size,
            "played_at": time.time(),
        }
        self._prune(keep=(video, keep_video))
        self._save()
        return True

    def remove(self, video):
        item = self.entries.pop(video, None)
        if not item:
            return False
        (self.folder / item["file"]).unlink(missing_ok=True)
        self._save()
        return True

    async def keep_to_music(self, video, music_dir, cover_path=""):
        """Converts a cached stream into a tagged MP3 inside <music_dir>/Saved and removes the cache copy."""
        item = self.entries.get(video)
        if not item:
            return None
        source = self.folder / item["file"]
        if not source.exists():
            del self.entries[video]
            self._save()
            return None
        saved_dir = Path(music_dir) / "Saved"
        saved_dir.mkdir(parents=True, exist_ok=True)
        title = (item.get("title") or video).strip()
        artist = (item.get("artist") or "").strip()
        album = (item.get("album") or "").strip()
        base = f"{artist} - {title}" if artist else title
        safe = re.sub(r'[\\/:*?"<>|\x00-\x1f]+', "_", base).strip(" .")[:140] or video
        target = saved_dir / f"{safe} [{video}].mp3"
        if not target.exists():
            temp = saved_dir / f".{video}.{uuid.uuid4().hex[:8]}.part.mp3"
            has_cover = bool(cover_path) and Path(cover_path).exists()
            cmd = ["ffmpeg", "-v", "error", "-y", "-i", str(source)]
            if has_cover:
                cmd += ["-i", str(cover_path), "-map", "0:a", "-map", "1:v", "-c:v", "mjpeg", "-disposition:v", "attached_pic"]
            else:
                cmd += ["-map", "0:a"]
            cmd += ["-c:a", "libmp3lame", "-q:a", "2", "-id3v2_version", "3",
                    "-metadata", f"title={title}",
                    "-metadata", f"artist={artist}",
                    "-metadata", f"album={album}",
                    "-metadata", f"purl=https://www.youtube.com/watch?v={video}",
                    str(temp)]
            process = await asyncio.create_subprocess_exec(*cmd, stdin=asyncio.subprocess.DEVNULL,
                                                           stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.PIPE)
            try:
                _, stderr = await asyncio.wait_for(process.communicate(), 60)
            except asyncio.TimeoutError:
                process.kill()
                await process.wait()
                temp.unlink(missing_ok=True)
                raise RuntimeError("Saving timed out")
            if process.returncode != 0 or not temp.exists():
                temp.unlink(missing_ok=True)
                raise RuntimeError(stderr.decode(errors="replace").strip() or "ffmpeg could not save the song")
            temp.replace(target)
        self.remove(video)
        return str(target.relative_to(Path(music_dir)))
