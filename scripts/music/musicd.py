#!/usr/bin/env python3
"""Music in the background: one queue of local files and YouTube Music, for services/Music.qml.

    python3 musicd.py --start     # start it, unless it runs, apart from the shell so that it survives reloads
    python3 musicd.py             # run it here
    journalctl --user -u bogo-music

It listens on $XDG_RUNTIME_DIR/bogo-music/music.sock. Each line is one JSON object:
    → {"id": 1, "cmd": "search", "query": "night"}      ← {"id": 1, "ok": true, "result": {…}}
    ← {"event": "state", …}                             to everyone, when something changes
Clients name songs by id: "f:<path in the music folder>" or "y:<video>".

Nothing here has access to a Google account: searches and playlists are read anonymously (ytm.py), and songs are streamed
without cookies (ytdlp.py)."""

import sys

sys.dont_write_bytecode = True

import asyncio
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import subprocess
import time

from backoff import Backoff
from library import Library
from lyrics import Lyrics
from mpv import Mpv, MpvError, mpris_plugin
from names import LinkError, fold, match_score, playlist_id, video_id
from player import Player
from playqueue import Queue
from storage import read_json, write_json
from trackcache import TrackCache
from ytm import Ytm, YtmError

HERE = Path(__file__).resolve().parent
UNIT = "bogo-music"
PLAYLIST_FRESH = 60 * 60
SCAN_PAUSE = 20
SLEEP_MODES = ("", "15m", "30m", "60m", "song")
SLEEP_SECONDS = {"15m": 15 * 60, "30m": 30 * 60, "60m": 60 * 60}


def place(variable, default):
    return Path(os.environ.get(variable) or Path.home() / default)


def runtime_folder():
    if os.environ.get("MUSICD_RUNTIME"):  # For tests
        return Path(os.environ["MUSICD_RUNTIME"])
    return Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / UNIT


def music_folder():
    if os.environ.get("MUSICD_FOLDER"):
        return Path(os.environ["MUSICD_FOLDER"])
    try:
        found = re.search(r'^XDG_MUSIC_DIR="(.+)"', (place("XDG_CONFIG_HOME", ".config") / "user-dirs.dirs").read_text(), re.M)
    except OSError:
        found = None
    folder = Path(found[1].replace("$HOME", str(Path.home()))) if found else Path.home() / "Music"
    return folder if folder != Path.home() else Path.home() / "Music"


def source_stamp():
    return sorted((path.name, path.stat().st_mtime_ns) for path in HERE.glob("*.py"))


def missing_programs():
    missing = [name for name, program in (("mpv", os.environ.get("MUSICD_MPV", "mpv")), ("yt-dlp", os.environ.get("MUSICD_YTDLP", "yt-dlp")),
                                          ("ffmpeg", "ffprobe")) if not shutil.which(program)]
    import importlib.util
    importlib.invalidate_caches()
    if not importlib.util.find_spec("ytmusicapi"):
        missing.append("python-ytmusicapi")
    if not mpris_plugin():
        missing.append("mpv-mpris")
    return missing


class Daemon:
    def __init__(self, runtime, state, cache, music, mpv_factory=None, ytm_factory=None, lyrics_fetcher=None):
        self.runtime, self.state_file = Path(runtime), Path(state) / "state.json"
        self.playlists_file = Path(state) / "playlists.json"
        self.liked_file = Path(state) / "liked.json"
        self.backoff = Backoff(self.runtime / "youtube-pause.json")
        self.library = Library(music, cache)
        self.track_cache = TrackCache(cache)
        self.lyrics = Lyrics(cache, lyrics_fetcher)
        self.ytm = Ytm(self.backoff, ytm_factory)
        self.queue = Queue()
        saved = read_json(self.state_file, {})
        self.queue.load(saved.get("queue") or {})
        self.player = Player(self.queue, self.library, self.backoff, mpv_factory or (lambda *on: Mpv(self.runtime / "mpv.sock", *on)),
                             {"MUSICD_BLOCK_FILE": str(self.backoff.path)}, self.changed, self.notify,
                             cache=self.track_cache, on_cached=self._on_cached, on_sleep_fired=self._on_sleep_fired)
        self.player.position = float(saved.get("position") or 0)
        self.player.duration = self.queue.entry()["track"]["duration"] if self.queue.entry() else 0
        self.player.volume = max(0, min(100, int(saved.get("volume", 100))))
        self.lyrics_enabled = bool(saved.get("lyricsEnabled", False))
        self.playlists = read_json(self.playlists_file, [])
        self.liked = read_json(self.liked_file, [])
        self.found = {}  # Songs from searches
        self.clients = set()
        self.missing = missing_programs()
        self.stamp = source_stamp()
        self.ended = asyncio.Event()
        self.restart = False
        self.tasks = set()
        self._dirty = set()
        self._save_at = None
        self._scanned = -SCAN_PAUSE
        self._positions = 0
        self.radio_mode = False
        self.radio_loading = False
        self.radio_seed = ""
        self._radio_gen = 0
        self._normal_upcoming = None
        self.sleep_mode = ""
        self.sleep_until = 0.0
        self._sleep_handle = None

    # Out to the clients

    def spawn(self, coroutine):
        task = asyncio.ensure_future(coroutine)
        self.tasks.add(task)
        task.add_done_callback(self.tasks.discard)
        return task

    def send(self, message, clients=None):
        line = json.dumps(message, ensure_ascii=False).encode() + b"\n"
        for writer in list(self.clients if clients is None else clients):
            if not writer.is_closing():
                writer.write(line)

    def notify(self, text):
        self.send({"event": "notice", "text": text})

    def changed(self, what):
        """Tells the clients soon, once for all changes of the moment."""
        if not self._dirty:
            asyncio.get_running_loop().call_soon(self._flush)
        self._dirty.add(what)
        self._positions += what == "position"
        if what in ("state", "queue") or self._positions >= 10:
            self._positions = 0
            if not self._save_at:
                self._save_at = asyncio.get_running_loop().call_later(1, self.save)

    def _on_cached(self):
        self.changed("cached")
        self.changed("queue")

    def _on_sleep_fired(self):
        self._cancel_sleep_timer()
        self.sleep_mode = ""
        self.sleep_until = 0.0
        self.changed("state")

    def _cancel_sleep_timer(self):
        if self._sleep_handle:
            self._sleep_handle.cancel()
            self._sleep_handle = None

    def _flush(self):
        dirty, self._dirty = self._dirty, set()
        for what in ("queue", "state", "playlists", "cached", "library", "position"):
            if what in dirty:
                self.send(self.event(what))

    def event(self, what):
        player = self.player
        if what == "position":
            return {"event": "position", "position": round(player.position, 1)}
        if what == "queue":
            return {"event": "queue", "current": self.queue.current,
                    "entries": [{"uid": entry["uid"], **self.public(entry["track"])} for entry in self.queue.entries]}
        if what == "cached":
            return {"event": "cached", "tracks": [self.public(track) for track in self.track_cache.tracks()],
                    "bytes": self.track_cache.total_bytes(), "limit": self.track_cache.max_bytes}
        if what == "library":
            return {"event": "library", "songs": len(self.library.tracks), "scanning": self.library.scanning,
                    "done": self.library.done, "total": self.library.total}
        if what == "playlists":
            return {"event": "playlists", "playlists": [
                {**{key: playlist.get(key) for key in ("id", "title", "author", "thumb")}, "count": len(playlist["tracks"]),
                 "duration": sum(track["duration"] for track in playlist["tracks"])} for playlist in self.playlists],
                "liked": {"id": "liked", "title": "Liked", "count": len(self.liked),
                          "duration": sum(track.get("duration", 0) for track in self.liked)},
                "likedIds": [track["id"] for track in self.liked],
                "likedVideos": [track["video"] for track in self.liked if track.get("video")],
                "folders": [{"name": group["name"], "count": len(group["tracks"]), "duration": sum(track["duration"] for track in group["tracks"]),
                             "first": next((track["id"] for track in group["tracks"] if track["cover"]), "")} for group in self.library.groups("folder")]}
        return {"event": "state", "current": self.queue.current, "playing": player.playing, "loading": player.loading, "position": round(player.position, 1),
                "duration": round(player.duration, 1), "shuffle": self.queue.shuffle, "repeat": self.queue.repeat,
                "volume": player.volume, "sleepMode": self.sleep_mode, "sleepUntil": round(self.sleep_until, 1),
                "lyricsEnabled": self.lyrics_enabled,
                "blockedUntil": self.backoff.until(), "missing": self.missing,
                "radio": self.radio_mode, "radioLoading": self.radio_loading,
                "mpv": player.mpv.process.pid if player.mpv.running else 0}

    def public(self, track):
        """What a client needs of a song."""
        shown = {key: track.get(key) for key in ("id", "title", "artist", "album", "duration", "source", "video", "folder", "thumb")}
        if track["source"] == "local":
            shown["cover"] = bool(track.get("cover"))
        else:
            copy = self.library.copy_of(track)
            shown["copy"] = bool(copy)
            shown["cached"] = bool(not copy and track.get("video") and self.track_cache.has(track["video"]))
        return shown

    def save(self):
        if self._save_at:
            self._save_at.cancel()
            self._save_at = None
        write_json(self.state_file, {"queue": self.queue.dump(), "position": round(self.player.position, 1),
                                     "volume": self.player.volume, "lyricsEnabled": self.lyrics_enabled})

    def save_playlists(self):
        write_json(self.playlists_file, self.playlists)
        self.changed("playlists")

    def save_liked(self):
        write_json(self.liked_file, self.liked)
        self.changed("playlists")
        self.send({"event": "playlist", "id": "liked"})

    # Songs

    def find(self, key):
        """A song by its id."""
        if track := self.library.tracks.get(key) or self.found.get(key) or self.track_cache.by_id(key):
            return track
        for track in self.liked:
            if track["id"] == key:
                return track
        for playlist in self.playlists:
            for track in playlist["tracks"]:
                if track["id"] == key:
                    return track
        return next((entry["track"] for entry in self.queue.entries if entry["track"]["id"] == key), None)

    def find_all(self, keys):
        known = {entry["track"]["id"]: entry["track"] for entry in self.queue.entries}
        known |= {track["id"]: track for track in self.track_cache.tracks()}
        known |= {track["id"]: track for track in self.liked}
        known |= {track["id"]: track for playlist in self.playlists for track in playlist["tracks"]} | self.found | self.library.tracks
        return [known[key] for key in keys if key in known]

    async def scan(self, force=False):
        if not force and time.monotonic() - self._scanned < SCAN_PAUSE:
            return
        self._scanned = time.monotonic()
        changed = await self.library.scan(lambda: self.changed("library"))
        self._scanned = time.monotonic()
        self.changed("library")
        if changed:
            self.changed("playlists")
            await self.player.library_changed()

    def playlist(self, key):
        return next((playlist for playlist in self.playlists if playlist["id"] == key), None)

    async def fetch_playlist(self, key):
        fetched = {**await self.ytm.playlist(key), "fetched": time.time()}
        at = next((i for i, playlist in enumerate(self.playlists) if playlist["id"] == key), None)
        if at is not None:
            self.playlists[at] = fetched
        return fetched

    async def refresh_playlist(self, key):
        try:
            await self.fetch_playlist(key)
        except (YtmError, LinkError) as error:
            self.notify(f"Not updated: {error}")
        else:
            if self.playlist(key):
                self.save_playlists()
                self.send({"event": "playlist", "id": key})

    # Commands: each returns the result for the client

    async def cmd_opened(self):
        """The window was opened: a moment to look for what has changed."""
        self.missing = missing_programs()
        self.changed("state")
        if source_stamp() != self.stamp and not self.player.playing:
            self.restart = True
            self.ended.set()
            return
        self.spawn(self.scan())

    async def cmd_search(self, query):
        """Songs on this computer, cached online songs, and saved playlists. Never asks YouTube."""
        terms = fold(query).split()
        if not terms:
            return {"local": [], "cached": [], "playlists": []}
        local = self.library.search(terms)
        shown = {track["id"] for track in local}
        shown_videos = {track["video"] for track in local if track.get("video")}
        cached = [track for track in self.track_cache.search(terms)
                  if track["id"] not in shown and track.get("video") not in shown_videos]
        shown |= {track["id"] for track in cached}
        others = {}
        for tracks in (self.liked, *(playlist["tracks"] for playlist in self.playlists)):
            for track in tracks:
                if track["id"] not in others and track["id"] not in shown and (score := match_score(track, terms)):
                    copy = self.library.copy_of(track)
                    if not copy or not ({copy["id"]} | {other["id"] for other in local if other["video"] == track["video"]}) & shown:
                        others[track["id"]] = (score, track)
        ordered = sorted(others.values(), key=lambda pair: -pair[0])
        return {"local": list(map(self.public, local)), "cached": list(map(self.public, cached)),
                "playlists": [self.public(track) for _, track in ordered[:100]]}

    async def cmd_search_online(self, query):
        """Songs on YouTube Music. Only for a search the user submitted."""
        if not query.strip():
            return []
        video = video_id(query)
        tracks = await (self.ytm.song(video) if video else self.ytm.search(query))
        self.found |= {track["id"]: track for track in tracks}
        return list(map(self.public, tracks))

    async def cmd_local(self, by="folder"):
        return [{"name": group["name"], "tracks": list(map(self.public, group["tracks"]))} for group in self.library.groups(by)]

    async def cmd_playlist(self, key):
        if key == "liked":
            return list(map(self.public, self.liked))
        playlist = self.playlist(key)
        if not playlist:
            raise LinkError("That playlist is not there any more")
        if time.time() - playlist["fetched"] > PLAYLIST_FRESH and not self.backoff.until():
            self.spawn(self.refresh_playlist(key))
        return list(map(self.public, playlist["tracks"]))

    async def cmd_playlist_add(self, link):
        key = playlist_id(link)
        if not key:
            raise LinkError("That is not a link to a playlist")
        if not self.playlist(key):
            fetched = await self.fetch_playlist(key)
            if not self.playlist(key):
                self.playlists.append(fetched)
                self.save_playlists()
        return {"id": key}

    async def cmd_playlist_remove(self, key):
        playlist = self.playlist(key)
        if playlist:
            self.player.undo_steps.append(("playlist", (self.playlists.index(playlist), playlist)))
            self.playlists.remove(playlist)
            self.save_playlists()

    async def cmd_playlist_refresh(self, key):
        await self.refresh_playlist(key)

    def _save_normal_upcoming(self):
        if self._normal_upcoming is None:
            self._normal_upcoming = [entry["track"] for entry in self.queue.entries[self.queue.index + 1:]]

    def _clear_radio(self):
        if not (self.radio_mode or self.radio_loading or self._normal_upcoming is not None):
            return
        self._radio_gen += 1
        self.radio_mode = False
        self.radio_loading = False
        self.radio_seed = ""
        self._normal_upcoming = None
        self.changed("state")

    def _start_radio_fetch(self, video):
        self._radio_gen += 1
        gen = self._radio_gen
        self.radio_seed = video
        self.radio_loading = True
        self.changed("state")

        async def fetch():
            try:
                tracks = await self.ytm.radio(video)
            except (YtmError, LinkError) as error:
                if self._radio_gen == gen:
                    self.radio_loading = False
                    self.changed("state")
                    self.notify(str(error))
                return
            if self._radio_gen != gen or not self.radio_mode:
                return
            self.found |= {track["id"]: track for track in tracks}
            self.radio_loading = False
            self.changed("state")
            await self.player.replace_upcoming(tracks)

        self.spawn(fetch())

    async def cmd_play(self, ids, start=None):
        """A new queue, from the song at start."""
        first = ids[start] if start is not None and 0 <= start < len(ids) else None
        tracks = self.find_all(ids)
        if not tracks:
            raise LinkError("Those songs are not there any more")
        self._clear_radio()
        place = next((i for i, track in enumerate(tracks) if track["id"] == first), None)
        await self.player.replace(tracks, place)

    async def cmd_play_next(self, ids):
        await self.player.play_next(self.find_all(ids))

    async def cmd_play_radio(self, key):
        tracks = self.find_all([key])
        if not tracks:
            raise LinkError("That song is not there any more")
        track = tracks[0]
        if not track.get("video"):
            await self.player.play_next([track])
            return
        self._save_normal_upcoming()
        self.radio_mode = True
        await self.player.play_seed(track)
        self._start_radio_fetch(track["video"])

    async def cmd_set_radio(self, on=None):
        target = (not self.radio_mode) if on is None else bool(on)
        if target == self.radio_mode:
            return self.radio_mode
        if target:
            self.radio_mode = True
            entry = self.queue.entry()
            if entry and entry["track"].get("video"):
                self._save_normal_upcoming()
                self._start_radio_fetch(entry["track"]["video"])
            else:
                self.changed("state")
        else:
            saved = self._normal_upcoming
            self._clear_radio()
            if saved is not None:
                await self.player.replace_upcoming(saved)
        return self.radio_mode

    async def cmd_add(self, ids):
        tracks = self.find_all(ids)
        await self.player.append(tracks)
        return len(tracks)

    async def cmd_jump(self, uid):
        await self.player.play(uid)

    async def cmd_toggle(self, play=None):
        await self.player.toggle(play)

    async def cmd_next(self):
        await self.player.step(1)

    async def cmd_previous(self):
        await self.player.step(-1)

    async def cmd_seek(self, to=None, by=0):
        await self.player.seek(to, by)

    async def cmd_shuffle(self, on=None):
        await self.player.set_shuffle(on)

    async def cmd_repeat(self, repeat=None):
        await self.player.set_repeat(repeat)

    async def cmd_remove(self, uid):
        await self.player.remove(uid)

    async def cmd_move(self, uid, by):
        await self.player.move(uid, by)

    async def cmd_clear(self):
        await self.player.clear()

    async def cmd_undo(self):
        """Takes back the last change to the queue or the playlists."""
        if not self.player.undo_steps:
            return False
        kind, value = self.player.undo_steps.pop()
        if kind == "playlist":
            at, playlist = value
            if not self.playlist(playlist["id"]):
                self.playlists.insert(at, playlist)
                self.save_playlists()
        else:
            await self.player.restore(value)
        return True

    async def cmd_cached(self):
        return {"tracks": [self.public(track) for track in self.track_cache.tracks()],
                "bytes": self.track_cache.total_bytes(), "limit": self.track_cache.max_bytes}

    async def cmd_cache_remove(self, video):
        if self.track_cache.remove(video):
            self.changed("cached")
            self.changed("queue")
            return True
        return False

    async def cmd_cache_keep(self, video):
        """Saves a cached online song permanently into ~/Music/Saved with tags and cover."""
        track = self.track_cache.by_id(f"y:{video}")
        if not track:
            raise LinkError("That song is not in the cache")
        cover_path = await self.library.remote_cover(track.get("thumb") or "") if track.get("thumb") else ""
        try:
            rel_path = await self.track_cache.keep_to_music(video, self.library.folder, cover_path)
        except RuntimeError as error:
            raise LinkError(str(error))
        if not rel_path:
            raise LinkError("That song is not in the cache")
        self.changed("cached")
        await self.scan(force=True)
        self.changed("queue")
        return {"path": rel_path, "title": track["title"]}

    async def cmd_like(self, key):
        """Adds or removes a song from the local Liked playlist."""
        track = self.find(key)
        video = track.get("video") if track else (key[2:] if key.startswith("y:") else None)
        existing = next((i for i, item in enumerate(self.liked)
                         if item["id"] == key or (video and item.get("video") == video)), None)
        if existing is not None:
            removed = self.liked.pop(existing)
            self.save_liked()
            return {"liked": False, "title": removed["title"]}
        if not track:
            raise LinkError("That song is not there any more")
        stored = {k: track.get(k) for k in ("id", "title", "artist", "album", "duration", "source", "video", "folder", "thumb", "cover")}
        self.liked.insert(0, stored)
        self.save_liked()
        return {"liked": True, "title": stored["title"]}

    async def cmd_volume(self, level=None, by=0):
        return await self.player.set_volume(level, by)

    async def cmd_sleep(self, mode=None):
        """Cycles or sets the sleep timer: 15m, 30m, 60m, end of song, off."""
        if mode is None:
            nxt = SLEEP_MODES[(SLEEP_MODES.index(self.sleep_mode) + 1) % len(SLEEP_MODES)] if self.sleep_mode in SLEEP_MODES else SLEEP_MODES[1]
        elif mode in ("", "off"):
            nxt = ""
        elif mode in SLEEP_MODES:
            nxt = mode
        else:
            raise LinkError("Unknown sleep timer mode")
        self._cancel_sleep_timer()
        self.sleep_mode = nxt
        self.sleep_until = 0.0
        await self.player.set_sleep_after_song(nxt == "song")
        if nxt in SLEEP_SECONDS:
            seconds = SLEEP_SECONDS[nxt]
            self.sleep_until = time.time() + seconds
            loop = asyncio.get_running_loop()
            self._sleep_handle = loop.call_later(seconds, lambda: self.spawn(self._sleep_expired()))
        self.changed("state")
        return {"mode": self.sleep_mode, "until": round(self.sleep_until, 1)}

    async def _sleep_expired(self):
        self._sleep_handle = None
        if not self.sleep_mode or self.sleep_mode == "song":
            return
        self.sleep_mode = ""
        self.sleep_until = 0.0
        await self.player.toggle(False)
        self.changed("state")
        self.notify("Sleep timer paused playback")

    async def cmd_lyrics_enable(self, on=True):
        self.lyrics_enabled = bool(on)
        self.changed("state")
        return self.lyrics_enabled

    async def cmd_lyrics(self, key):
        if not self.lyrics_enabled:
            return {"enabled": False, "status": "disabled", "synced": [], "plain": "", "error": ""}
        track = self.find(key)
        if not track:
            return {"enabled": True, "status": "not_found", "synced": [], "plain": "", "error": ""}
        result = await self.lyrics.get(track)
        return {"enabled": True, **result}

    async def cmd_cover(self, key):
        """The local path of a song's cover (extracted from file, or downloaded thumbnail for online songs)."""
        track = self.find(key)
        if not track:
            return ""
        if track["source"] == "local":
            local = self.library.tracks.get(key)
            return await self.library.cover(local) if local else ""
        copy = self.library.copy_of(track)
        if copy and copy.get("cover"):
            return await self.library.cover(copy)
        if track.get("thumb"):
            return await self.library.remote_cover(track["thumb"])
        return ""

    async def cmd_quit(self):
        self.ended.set()

    async def answer(self, line, writer):
        request = {}
        try:
            request = json.loads(line)
            command = getattr(self, "cmd_" + request["cmd"])
            result = await command(**{key: value for key, value in request.items() if key not in ("id", "cmd")})
            answer = {"id": request.get("id"), "ok": True, "result": result}
        except (YtmError, LinkError) as error:
            answer = {"id": request.get("id"), "ok": False, "error": str(error)}
            self.changed("state")  # YouTube may want a pause now
        except (MpvError, FileNotFoundError) as error:
            self.missing = missing_programs()
            self.changed("state")
            answer = {"id": request.get("id"), "ok": False,
                      "error": "mpv is not installed" if "mpv" in self.missing else str(error)}
        except Exception as error:  # A bad request must not end the music
            print(f"{type(error).__name__}: {error} in {line[:200]!r}", flush=True)
            answer = {"id": request.get("id") if isinstance(request, dict) else None, "ok": False, "error": "Something went wrong"}
        self._flush()  # What the command changed comes before its answer
        self.send(answer, [writer])

    async def client(self, reader, writer):
        self.clients.add(writer)
        for what in ("library", "playlists", "cached", "queue", "state"):
            self.send(self.event(what), [writer])
        try:
            while line := await reader.readline():
                self.spawn(self.answer(line, writer))
        except (OSError, ValueError):
            pass
        finally:
            self.clients.discard(writer)
            writer.close()

    async def run(self):
        path = self.runtime / "music.sock"
        path.unlink(missing_ok=True)
        server = await asyncio.start_unix_server(self.client, path, limit=4 * 1024 * 1024)
        for number in (signal.SIGTERM, signal.SIGINT):
            asyncio.get_running_loop().add_signal_handler(number, self.ended.set)
        self.spawn(self.player.watch())
        self.spawn(self.player.tick())
        self.spawn(self.scan())
        await self.ended.wait()
        self._cancel_sleep_timer()
        self.save()
        server.close()
        for writer in list(self.clients):
            writer.close()
        await self.player.mpv.stop()
        path.unlink(missing_ok=True)
        for task in list(self.tasks):
            task.cancel()
        await asyncio.gather(*self.tasks, return_exceptions=True)


def alive():
    try:
        with socket.socket(socket.AF_UNIX) as probe:
            probe.connect(str(runtime_folder() / "music.sock"))
        return True
    except OSError:
        return False


def start():
    """Starts the daemon as a unit of the user's systemd, or as a process of its own without one."""
    if alive():
        return 0
    command = [sys.executable, str(HERE / "musicd.py")]
    if not os.environ.get("MUSICD_NO_SYSTEMD") and shutil.which("systemd-run"):
        passed = [f"--setenv={name}={value}" for name, value in os.environ.items()
                  if name == "PATH" or name.startswith("MUSICD_") or re.fullmatch(r"XDG_(CONFIG|STATE|CACHE|DATA)_HOME", name)]
        result = subprocess.run(["systemd-run", "--user", "--quiet", "--collect", f"--unit={UNIT}", "--description=Music player of the shell",
                                 *passed, *command], capture_output=True, text=True)
        if result.returncode == 0 or "already loaded" in result.stderr:
            return wait_until_alive()
    subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return wait_until_alive()


def wait_until_alive():
    for _ in range(100):
        if alive():
            return 0
        time.sleep(0.05)
    print("The music daemon did not start", file=sys.stderr)
    return 1


def main():
    if "--start" in sys.argv[1:]:
        return start()
    runtime = runtime_folder()
    runtime.mkdir(mode=0o700, parents=True, exist_ok=True)
    lock = open(runtime / "lock", "w")  # Closed on exec, so a restart can take it again
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0  # It runs already

    async def run():
        daemon = Daemon(runtime, place("XDG_STATE_HOME", ".local/state") / UNIT, place("XDG_CACHE_HOME", ".cache") / UNIT, music_folder())
        await daemon.run()
        return daemon.restart

    if asyncio.run(run()):
        os.execv(sys.executable, [sys.executable, str(HERE / "musicd.py")])
    return 0


if __name__ == "__main__":
    sys.exit(main())
