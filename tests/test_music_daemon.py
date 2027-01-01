#!/usr/bin/env python3
"""Checks the music daemon (scripts/music) without mpv, YouTube or the real music folder.

Run: python3 tests/test_music_daemon.py
"""

import asyncio
import json
import os
from pathlib import Path
import random
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "scripts/music"), str(ROOT / "tests")]

from backoff import Backoff
from fake_mpv import FakeMpv
from library import Library, read_tags
from lyrics import parse_lrc
import mpv
import musicd
import names
from playqueue import Queue
from trackcache import TrackCache
import ytdlp
import ytm

BOT = "ERROR: [youtube] abc: Sign in to confirm you’re not a bot. Use --cookies-from-browser or --cookies"


def song(name, source="local", **more):
    key = ("f:" if source == "local" else "y:") + name
    return {"id": key, "title": name, "artist": "Band", "album": "", "duration": 200, "source": source, "video": None, "folder": "",
            **({"path": f"/music/{name}.mp3", "mtime": 1, "size": 1, "cover": False} if source == "local" else {"video": name, "thumb": ""}), **more}


def titles(entries):
    return [entry["track"]["title"] for entry in entries]


class Names(unittest.TestCase):
    def test_video_links(self):
        for text in ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", "https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVM",
                     "youtu.be/dQw4w9WgXcQ?si=x", " https://m.youtube.com/watch?v=dQw4w9WgXcQ "):
            self.assertEqual(names.video_id(text), "dQw4w9WgXcQ", text)
        for text in ("Listen: https://youtu.be/dQw4w9WgXcQ", "https://example.com/watch?v=dQw4w9WgXcQ", "", None, "night", "https://youtu.be/short"):
            self.assertIsNone(names.video_id(text), text)

    def test_video_in_file_name(self):
        self.assertEqual(names.file_video_id("Song-dQw4w9WgXcQ.mp3"), "dQw4w9WgXcQ")
        self.assertEqual(names.file_video_id("Song [a-b_c3d4e5F].m4a"), "a-b_c3d4e5F")
        self.assertIsNone(names.file_video_id("Artist-Performance.mp3"))

    def test_playlist_links(self):
        self.assertEqual(names.playlist_id("https://music.youtube.com/playlist?list=PLabcdefghijk&si=1"), "PLabcdefghijk")
        self.assertEqual(names.playlist_id("VLPLabcdefghijk"), "PLabcdefghijk")
        self.assertEqual(names.playlist_id("https://music.youtube.com/browse/MPREb_abcdefgh"), "MPREb_abcdefgh")
        self.assertIsNone(names.playlist_id("please play something"))
        for private in ("LM", "LL", "WL", "RDAMVMdQw4w9WgXcQ"):
            with self.assertRaises(names.LinkError):
                names.playlist_id("https://music.youtube.com/playlist?list=" + private)

    def test_shown_title(self):
        for title, shown in (("Dame - Low Life [Official HD Video]", "Dame - Low Life"), ("Blue (Official Audio) feat. X", "Blue feat. X"),
                             ("Night (Live in Kiel)", "Night (Live in Kiel)"), ("Low Life [WoW Song]", "Low Life [WoW Song]"), ("(Official Video)", "(Official Video)")):
            self.assertEqual(names.shown_title(title), shown)

    def test_same_song(self):
        a = {"title": "Blå Himmel (Official Video)", "artist": "Ebba & Tarn", "duration": 200}
        self.assertTrue(names.same_song(a, {"title": "Bla himmel", "artist": "Tarn", "duration": 202}))
        self.assertFalse(names.same_song(a, {"title": "Bla himmel", "artist": "Tarn", "duration": 260}))
        self.assertFalse(names.same_song(a, {"title": "Bla himmel", "artist": "Other", "duration": 200}))
        self.assertFalse(names.same_song(a, {"title": "Bla himmel (Live)", "artist": "Tarn", "duration": 200}))


class PlayQueue(unittest.TestCase):
    def queue(self, count=6, start=0, **settings):
        queue = Queue(random.Random(1))
        for key, value in settings.items():
            setattr(queue, key, value)
        queue.replace([song(letter) for letter in "abcdefgh"[:count]], start)
        return queue

    def test_shuffle_keeps_the_current_song_and_comes_back(self):
        queue = self.queue(start=2)
        queue.set_shuffle(True)
        self.assertEqual(titles(queue.entries)[:3], ["a", "b", "c"])
        self.assertNotEqual(titles(queue.entries)[3:], ["d", "e", "f"])
        self.assertEqual(sorted(titles(queue.entries)), list("abcdef"))
        queue.set_shuffle(False)
        self.assertEqual(titles(queue.entries), list("abcdef"))
        self.assertEqual(queue.entry()["track"]["title"], "c")

    def test_replace_with_shuffle_starts_with_the_chosen_song(self):
        queue = self.queue(start=3, shuffle=True)
        self.assertEqual(titles(queue.entries)[0], "d")
        self.assertEqual(sorted(titles(queue.entries)), list("abcdef"))

    def test_repeat(self):
        queue = self.queue(3, start=2)
        self.assertIsNone(queue.neighbour(1))
        queue.repeat = "all"
        self.assertEqual(queue.neighbour(1), queue.entries[0]["uid"])
        self.assertEqual(queue.neighbour(1, lambda entry: entry["track"]["title"] == "b"), queue.entries[1]["uid"])
        self.assertIsNone(queue.neighbour(1, lambda entry: False))

    def test_edit(self):
        queue = self.queue(4, start=1)
        queue.insert_next([song("x")])
        queue.append([song("y")])
        self.assertEqual(titles(queue.entries), ["a", "b", "x", "c", "d", "y"])
        queue.move(queue.entries[5]["uid"], -3)
        self.assertEqual(titles(queue.entries), ["a", "b", "y", "x", "c", "d"])
        before = queue.snapshot()
        self.assertTrue(queue.remove(queue.current))
        self.assertEqual(queue.entry()["track"]["title"], "y")
        queue.clear_upcoming()
        self.assertEqual(titles(queue.entries), ["a", "y"])
        queue.restore(before)
        self.assertEqual(titles(queue.entries), ["a", "b", "y", "x", "c", "d"])

    def test_survives_a_restart(self):
        queue = self.queue(start=2, shuffle=True, repeat="all")
        again = Queue()
        again.load(json.loads(json.dumps(queue.dump())))
        self.assertEqual(titles(again.entries), titles(queue.entries))
        self.assertEqual((again.index, again.shuffle, again.repeat), (queue.index, True, "all"))
        again.set_shuffle(False)
        self.assertEqual(titles(again.entries), list("abcdef"))
        again.load({"tracks": [song("a")], "natural": [7], "index": 9, "repeat": "?"})  # A damaged file
        self.assertEqual((titles(again.entries), again.current, again.repeat), (["a"], None, "off"))


class YouTube(unittest.TestCase):
    """What yt-dlp is given, and when it is left alone."""

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp(prefix="music-ytdlp-"))
        self.addCleanup(shutil.rmtree, self.folder)
        self.record = self.folder / "calls"
        fake = self.folder / "yt-dlp"
        fake.write_text(f"#!/bin/sh\nprintf '%s\\n' \"$*\" >> {self.record}\ncat {self.folder}/errors >&2 2>/dev/null\ntest ! -e {self.folder}/errors && echo '{{}}'\n")
        fake.chmod(0o755)
        self.environment = {**os.environ, "MUSICD_YTDLP": str(fake), "MUSICD_BLOCK_FILE": str(self.folder / "block")}

    def run_wrapper(self, *arguments):
        return subprocess.run([str(ROOT / "scripts/music/ytdlp.py"), *arguments], env=self.environment, capture_output=True, text=True)

    def test_never_cookies(self):
        result = self.run_wrapper("--cookies-from-browser", "firefox", "--cookies=/tmp/c", "--username", "me", "-J", "--",
                                  "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        self.assertEqual(result.returncode, 0, result.stderr)
        call = self.record.read_text().split()
        for needed in ("--ignore-config", "--no-cookies", "--no-cookies-from-browser"):
            self.assertIn(needed, call)
        self.assertFalse({"--cookies-from-browser", "--cookies=/tmp/c", "--cookies", "--username", "firefox", "me"} & set(call), call)
        self.assertEqual(call[-2:], ["--", "https://www.youtube.com/watch?v=dQw4w9WgXcQ"])

    def test_only_videos(self):
        self.assertEqual(self.run_wrapper("https://example.com/x").returncode, 2)
        self.assertEqual(self.run_wrapper("--exec=rm https://youtu.be/dQw4w9WgXcQ").returncode, 2)
        self.assertFalse(self.record.exists())

    def test_mpv_is_anonymous_too(self):
        arguments = mpv.arguments("/run/x")
        self.assertIn("--no-config", arguments)
        self.assertIn("--replaygain=track", arguments)
        self.assertTrue(any(a.startswith("--af=lavfi=[loudnorm=") for a in arguments), arguments)
        self.assertIn("--cookies=no", arguments)
        self.assertIn("--ytdl-raw-options=ignore-config=,no-cookies=,no-cookies-from-browser=", arguments)
        self.assertIn("--script-opts-append=ytdl_hook-all_formats=no", arguments)
        self.assertIn(f"--script-opts-append=ytdl_hook-ytdl_path={ROOT}/scripts/music/ytdlp.py", arguments)
        self.assertFalse([a for a in arguments if "cookies-file" in a or a.startswith("--ytdl-raw-options=cookies")])

    def test_fast_visionos_client_and_fallback(self):
        self.assertIn(ytdlp.FAST_EXTRACTOR_ARGS, ytdlp.command("dQw4w9WgXcQ"))
        self.assertIn("player_client=visionos", ytdlp.FAST_EXTRACTOR_ARGS)
        fake = self.folder / "yt-dlp"
        fake.write_text(f"""#!/bin/sh
printf '%s\\n' "$*" >> {self.record}
case "$*" in
  *player_client=visionos*) echo "ERROR: format unavailable" >&2; exit 1 ;;
  *) echo '{{}}' ;;
esac
""")
        fake.chmod(0o755)
        result = self.run_wrapper("https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.record.read_text().splitlines()
        self.assertEqual(len(calls), 2)
        self.assertIn("player_client=visionos", calls[0])
        self.assertIn(ytdlp.FALLBACK_EXTRACTOR_ARGS, calls[1])

    def test_bot_check_stops_further_requests(self):
        (self.folder / "errors").write_text(BOT)
        link = "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
        self.assertNotEqual(self.run_wrapper(link).returncode, 0)
        self.assertEqual(self.run_wrapper(link).returncode, 3)
        self.assertEqual(len(self.record.read_text().splitlines()), 1, "YouTube was asked again")

    def test_an_unavailable_video_is_no_bot_check(self):
        for text in ("ERROR: Video unavailable", "ERROR: Sign in to confirm your age. This video may be inappropriate", "ERROR: id 4290000"):
            self.assertFalse(Backoff(self.folder / "block").refused(text), text)
        for text in (BOT, BOT.replace("’", "'"), "HTTP Error 429: Too Many Requests"):
            self.assertTrue(Backoff(self.folder / "block").refused(text), text)

    def test_pauses_get_longer(self):
        now = [1000.0]
        backoff = Backoff(self.folder / "block", lambda: now[0])
        waits = []
        for _ in range(7):
            backoff.strike()
            backoff.strike()  # The same moment counts once
            waits.append((backoff.until() - now[0]) / 60)
            now[0] = backoff.until() + 1
            self.assertEqual(backoff.until(), 0)
        self.assertEqual(waits, [1, 2, 5, 15, 60, 60, 60])
        backoff.worked()
        backoff.strike()
        self.assertEqual(backoff.until() - now[0], 60)


class FakeYtm:
    """ytmusicapi.YTMusic"""
    calls = []
    fails = None

    def __init__(self, *arguments, **named):
        assert not arguments and not named, "YouTube Music must be used without an account"

    def _ask(self, *call):
        self.calls.append(call)
        if self.fails:
            raise self.fails

    def search(self, query, filter, limit):
        self._ask("search", query)
        return [{"videoId": "AAAAAAAAAA1", "title": "Night Ferry", "artists": [{"name": "Tarn"}], "duration_seconds": 181,
                 "album": {"name": "Sea"}, "thumbnails": [{"url": "https://x/s"}, {"url": "https://x/l"}]},
                {"videoId": None, "title": "Gone"},
                {"videoId": "AAAAAAAAAA2", "title": "Copper", "artists": [{"name": "Glass"}], "duration": "3:20"}]

    def get_playlist(self, key, limit):
        self._ask("playlist", key)
        return {"title": "Late Drive", "author": {"name": "Somebody"}, "thumbnails": [], "tracks": self.search("-", "songs", 1)[:1] + [
            {"videoId": "AAAAAAAAAA3", "title": "Harbor Lights", "artists": [{"name": "Ebba"}], "duration": "2:00"}]}

    def get_watch_playlist(self, videoId, radio=False, limit=25):
        self._ask("radio", videoId)
        return {"tracks": [
            {"videoId": videoId, "title": "Seed", "artists": [{"name": "Band"}], "duration": "3:00"},
            {"videoId": "BBBBBBBBBB1", "title": "Radio One", "artists": [{"name": "Halden"}], "duration": "3:10"},
            {"videoId": "BBBBBBBBBB2", "title": "Radio Two", "artists": [{"name": "Mio"}], "duration": "3:20"},
        ]}


class WithDaemon(unittest.IsolatedAsyncioTestCase):
    """The daemon with a stand-in for mpv and ytmusicapi, and real files made with ffmpeg."""

    @classmethod
    def setUpClass(cls):
        cls.music = Path(tempfile.mkdtemp(prefix="music-files-"))
        cls.addClassCleanup(shutil.rmtree, cls.music)
        picture = cls.music / ".cover.png"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=red:s=64x36", "-frames:v", "1", str(picture)], check=True)
        cls.files = [
            ("Ferry/Night Ferry.mp3", 2, {"title": "Night Ferry", "artist": "Tarn", "purl": "https://www.youtube.com/watch?v=AAAAAAAAAA1"}, True),
            ("Ferry/copy/Night Ferry.mp3", 1, {"title": "Night Ferry", "artist": "Tarn", "purl": "https://www.youtube.com/watch?v=AAAAAAAAAA1"}, False),
            ("Ferry/Ärger.m4a", 1, {"title": "Ärger im Hafen", "artist": "Øde", "comment": "More at https://youtu.be/AAAAAAAAAA3"}, False),
            ("Overgrown.mp3", 1, {"title": "Overgrown", "artist": "Ida", "album": "Night Garden"}, False),
            (".thumbnails/hidden.mp3", 1, {"title": "Hidden"}, False)]
        processes = []
        for name, length, tags, cover in cls.files:
            path = cls.music / name
            path.parent.mkdir(parents=True, exist_ok=True)
            processes.append(subprocess.Popen(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"sine=duration={length}",
                *(["-i", str(picture), "-map", "0", "-map", "1", "-c:v", "mjpeg", "-disposition:v", "attached_pic"] if cover else []),
                *[part for key, value in tags.items() for part in ("-metadata", f"{key}={value}")], str(path)]))
        assert not any(process.wait() for process in processes)

    async def asyncSetUp(self):
        self.folder = Path(tempfile.mkdtemp(prefix="musicd-"))
        self.addCleanup(shutil.rmtree, self.folder)
        FakeYtm.calls, FakeYtm.fails = [], None
        patch = mock.patch.object(ytm, "PAUSE", 0)
        patch.start()
        self.addCleanup(patch.stop)
        self.daemon = await self.start()

    async def start(self, lyrics_fetcher=None):
        (self.folder / "run").mkdir(exist_ok=True)
        daemon = musicd.Daemon(self.folder / "run", self.folder / "state", self.folder / "cache", self.music, FakeMpv, FakeYtm, lyrics_fetcher=lyrics_fetcher)
        self.notices = []
        daemon.notify = daemon.player.notify = self.notices.append
        await daemon.scan()
        task = asyncio.ensure_future(daemon.player.watch())
        self.addAsyncCleanup(self.end, task, daemon)
        return daemon

    async def end(self, task, daemon):
        if daemon._save_at:
            daemon._save_at.cancel()
        daemon._cancel_sleep_timer()
        task.cancel()
        await asyncio.gather(task, *daemon.tasks, return_exceptions=True)

    async def settle(self):
        """Until all events of mpv are handled."""
        for _ in range(200):
            await asyncio.sleep(0)
            if self.daemon.player.events.empty() and not self.daemon.player.lock.locked():
                await asyncio.sleep(0)
                if self.daemon.player.events.empty() and not self.daemon.player.lock.locked():
                    return
        self.fail("The player does not come to rest")

    async def play(self, *tracks, start=0):
        self.daemon.found |= {track["id"]: track for track in tracks}
        await self.daemon.cmd_play([track["id"] for track in tracks], start)
        await self.settle()
        return self.daemon.player.mpv

    def current(self):
        return self.daemon.queue.entry()["track"]["title"]

    # The library

    async def test_index(self):
        tracks = self.daemon.library.tracks
        self.assertEqual(set(tracks), {"f:" + name for name, *_ in self.files if not name.startswith(".")})
        ferry = tracks["f:Ferry/Night Ferry.mp3"]
        self.assertEqual((ferry["title"], ferry["artist"], ferry["folder"], ferry["video"], ferry["cover"]), ("Night Ferry", "Tarn", "Ferry", "AAAAAAAAAA1", True))
        self.assertIsNone(tracks["f:Ferry/Ärger.m4a"]["video"], "a link inside a comment is some other video")

    async def test_index_is_kept_and_only_changes_are_read(self):
        library = Library(self.music, self.folder / "cache")
        self.assertEqual(len(library.tracks), 4)
        with mock.patch("library.run", side_effect=AssertionError("read again")):
            self.assertFalse(await library.scan())
        extra = self.music / "New.mp3"
        shutil.copy(self.music / "Overgrown.mp3", extra)
        self.assertTrue(await library.scan())
        self.assertIn("f:New.mp3", library.tracks)
        extra.unlink()
        self.assertTrue(await library.scan())
        self.assertNotIn("f:New.mp3", library.tracks)

    def test_tags_without_names(self):
        track = read_tags(Path("/m/Some Song-dQw4w9WgXcQ.mp3"), {"format": {"duration": "N/A"}})
        self.assertEqual((track["title"], track["artist"], track["duration"], track["video"]), ("Some Song-dQw4w9WgXcQ", "", 0, "dQw4w9WgXcQ"))

    async def test_copies(self):
        library = self.daemon.library
        by_video = library.copy_of(song("other name", "ytm", video="AAAAAAAAAA1"))
        self.assertEqual(by_video["id"], "f:Ferry/Night Ferry.mp3", "the larger of two files")
        by_name = song("x", "ytm", title="Overgrown (Official Audio)", artist="Ida", duration=2)
        self.assertEqual(library.copy_of(by_name)["id"], "f:Overgrown.mp3")
        self.assertIsNone(library.copy_of({**by_name, "artist": "Nobody"}))
        self.assertIsNone(library.copy_of({**by_name, "duration": 90}))

    async def test_groups(self):
        groups = await self.daemon.cmd_local("folder")
        self.assertEqual([(group["name"], len(group["tracks"])) for group in groups], [("", 1), ("Ferry", 2), ("Ferry/copy", 1)])
        self.assertEqual([group["name"] for group in await self.daemon.cmd_local("artist")], ["Ida", "Øde", "Tarn"])
        self.assertEqual(len((await self.daemon.cmd_local("artist"))[2]["tracks"]), 1, "two copies are one song")
        self.assertEqual([track["title"] for track in (await self.daemon.cmd_local("title"))[0]["tracks"]][0], "Ärger im Hafen")

    async def test_cover(self):
        path = await self.daemon.cmd_cover("f:Ferry/Night Ferry.mp3")
        self.assertTrue(Path(path).exists())
        size = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=width,height", "-of", "csv=p=0", path], capture_output=True, text=True)
        self.assertEqual(size.stdout.strip(), "640,640")
        self.assertEqual(await self.daemon.cmd_cover("f:Overgrown.mp3"), "")

    # Searching

    async def test_offline_search_never_asks_youtube(self):
        await self.daemon.cmd_playlist_add("https://music.youtube.com/playlist?list=PLabcdefghijk")
        FakeYtm.calls.clear()
        found = await self.daemon.cmd_search("night")
        self.assertEqual([track["title"] for track in found["local"]][:1], ["Night Ferry"])
        self.assertIn("Overgrown", [track["title"] for track in found["local"]], "found by its album")
        self.assertEqual(found["playlists"], [], "a song with a file is not listed twice")
        self.assertEqual([track["title"] for track in (await self.daemon.cmd_search("harbor ebba"))["playlists"]], ["Harbor Lights"])
        self.assertEqual([track["title"] for track in (await self.daemon.cmd_search("arger ode"))["local"]], ["Ärger im Hafen"])
        self.assertEqual((await self.daemon.cmd_search("night nothing"))["local"], [])
        self.assertEqual(await self.daemon.cmd_search("  "), {"local": [], "cached": [], "playlists": []})
        self.assertEqual(FakeYtm.calls, [])

    async def test_online_search(self):
        found = await self.daemon.cmd_search_online("ferry")
        self.assertEqual([(track["title"], track["artist"], track["duration"], track["copy"]) for track in found],
                         [("Night Ferry", "Tarn", 181, True), ("Copper", "Glass", 200, False)])
        await self.daemon.cmd_search_online(" Ferry ")
        self.assertEqual(FakeYtm.calls, [("search", "ferry")], "the same search is not sent twice")
        await self.play(*[self.daemon.found[track["id"]] for track in found])
        self.assertEqual(self.daemon.player.mpv.urls(), [str(self.music / "Ferry/Night Ferry.mp3"), "https://www.youtube.com/watch?v=AAAAAAAAAA2"],
                         "the file plays instead of the stream")

    async def test_search_backs_off(self):
        FakeYtm.fails = RuntimeError("Server returned HTTP 429: Too Many Requests.")
        for _ in range(3):
            with self.assertRaises(ytm.YtmError):
                await self.daemon.cmd_search_online("ferry")
        self.assertEqual(len(FakeYtm.calls), 1)
        self.assertGreater(self.daemon.event("state")["blockedUntil"], time.time())
        self.assertTrue((await self.daemon.cmd_search("ferry"))["local"], "offline search still works")

    # Playlists

    async def test_playlists_are_kept(self):
        link = "https://music.youtube.com/playlist?list=PLabcdefghijk&si=abc"
        self.assertEqual(await self.daemon.cmd_playlist_add(link), {"id": "PLabcdefghijk"})
        await self.daemon.cmd_playlist_add(link)
        self.daemon = again = await self.start()
        shown = again.event("playlists")
        self.assertEqual([(entry["title"], entry["author"], entry["count"]) for entry in shown["playlists"]], [("Late Drive", "Somebody", 2)])
        self.assertEqual([folder["name"] for folder in shown["folders"]], ["", "Ferry", "Ferry/copy"])
        FakeYtm.calls.clear()
        self.assertEqual([track["title"] for track in await again.cmd_playlist("PLabcdefghijk")], ["Night Ferry", "Harbor Lights"])
        self.assertEqual(FakeYtm.calls, [], "read from the disk")
        await again.cmd_playlist_remove("PLabcdefghijk")
        self.assertEqual(json.loads(again.playlists_file.read_text()), [])
        self.assertTrue(await again.cmd_undo())
        self.assertEqual(len(json.loads(again.playlists_file.read_text())), 1)

    async def test_playlist_that_cannot_be_added(self):
        FakeYtm.fails = KeyError("contents")
        with self.assertRaisesRegex(names.LinkError, "private"):
            await self.daemon.cmd_playlist_add("https://music.youtube.com/playlist?list=PLabcdefghijk")
        with self.assertRaises(names.LinkError):
            await self.daemon.cmd_playlist_add("no link")
        self.assertEqual(self.daemon.playlists, [])

    # Playing

    async def test_mpv_knows_the_songs_around(self):
        fake = await self.play(*map(song, "abcd"), start=1)
        self.assertEqual(fake.urls(), ["/music/a.mp3", "/music/b.mp3", "/music/c.mp3"])
        fake.finish()
        await self.settle()
        self.assertEqual((self.current(), fake.urls()), ("c", ["/music/b.mp3", "/music/c.mp3", "/music/d.mp3"]))
        fake.finish()
        await self.settle()
        fake.finish()
        await self.settle()
        self.assertEqual((self.current(), self.daemon.player.playing, fake.played), ("d", False, [f"/music/{x}.mp3" for x in "bcd"]))
        await self.daemon.cmd_toggle()
        await self.settle()
        self.assertEqual((fake.played[-1], self.daemon.player.playing), ("/music/d.mp3", True))

    async def test_changes_reach_mpv_without_a_break(self):
        fake = await self.play(*map(song, "abc"))
        self.daemon.found["f:x"] = song("x")
        await self.daemon.cmd_move(self.daemon.queue.entries[2]["uid"], -1)
        await self.settle()
        self.assertEqual(fake.urls(), ["/music/a.mp3", "/music/c.mp3"])
        await self.daemon.cmd_remove(self.daemon.queue.entries[1]["uid"])
        await self.daemon.cmd_repeat("one")
        await self.settle()
        self.assertEqual((fake.urls(), fake.properties["loop-file"]), (["/music/b.mp3", "/music/a.mp3", "/music/b.mp3"], "inf"))
        await self.daemon.cmd_repeat("all")
        await self.settle()
        self.assertEqual(fake.urls(), ["/music/b.mp3", "/music/a.mp3", "/music/b.mp3"])
        await self.daemon.cmd_remove(self.daemon.queue.entries[1]["uid"])
        await self.settle()
        self.assertEqual((fake.urls(), fake.properties["loop-file"]), (["/music/a.mp3"], "inf"), "a single song repeats")
        self.assertEqual(fake.played, ["/music/a.mp3"])
        await self.daemon.cmd_play_next(["f:x"])
        await self.settle()
        self.assertEqual((self.current(), fake.played[-1]), ("x", "/music/x.mp3"))

    async def test_transport(self):
        fake = await self.play(*map(song, "abc"), start=1)
        fake.properties["time-pos"] = 50.0
        await self.daemon.player._read_position()
        await self.daemon.cmd_seek(by=10)
        self.assertEqual(fake.properties["time-pos"], 60)
        await self.daemon.cmd_previous()
        self.assertEqual((self.current(), fake.properties["time-pos"]), ("b", 0), "first back to the start of the song")
        await self.daemon.cmd_previous()
        await self.settle()
        self.assertEqual(self.current(), "a")
        await self.daemon.cmd_toggle()
        await self.settle()
        self.assertFalse(self.daemon.player.playing)
        await self.daemon.cmd_next()
        await self.settle()
        self.assertEqual((self.current(), self.daemon.player.playing), ("b", True))

    async def test_quick_presses_all_count(self):
        await self.play(*map(song, "abcd"))
        await asyncio.gather(*[self.daemon.cmd_repeat() for _ in range(2)], *[self.daemon.cmd_shuffle() for _ in range(3)], *[self.daemon.cmd_next() for _ in range(3)])
        await self.settle()
        self.assertEqual((self.daemon.queue.repeat, self.daemon.queue.shuffle, self.daemon.queue.index), ("one", True, 3))

    async def test_undo(self):
        fake = await self.play(*map(song, "abc"), start=1)
        fake.properties["time-pos"] = 42.0
        await self.daemon.player._read_position()
        await self.play(song("z"))
        self.assertEqual(titles(self.daemon.queue.entries), ["z"])
        await self.daemon.cmd_undo()
        await self.settle()
        self.assertEqual((self.current(), titles(self.daemon.queue.entries), fake.playlist[fake.at]["options"]["start"]), ("b", ["a", "b", "c"], "42.0"))
        await self.daemon.cmd_clear()
        self.assertEqual(titles(self.daemon.queue.entries), ["a", "b"])
        await self.daemon.cmd_clear()
        await self.settle()
        self.assertEqual((self.daemon.queue.entries, self.daemon.player.playing), ([], False))

    async def test_queue_survives_a_restart_paused(self):
        fake = await self.play(*map(song, "abc"), start=1)
        fake.properties["time-pos"] = 42.0
        await self.daemon.player._read_position()
        self.daemon.save()
        self.daemon = await self.start()
        state = self.daemon.event("state")
        self.assertEqual((self.current(), state["playing"], state["position"], state["duration"]), ("b", False, 42.0, 200))
        self.assertEqual(self.daemon.player.mpv.played, [])
        await self.daemon.cmd_toggle()
        await self.settle()
        fake = self.daemon.player.mpv
        self.assertEqual(fake.playlist[fake.at]["options"], {"force-media-title": "b", "start": "42.0"})

    async def test_bot_check_goes_on_with_files(self):
        fake = self.daemon.player.mpv

        def broken(url):
            if url.startswith("https"):
                if not self.daemon.backoff.until():
                    self.daemon.backoff.strike()  # As ytdlp.py does
                return True
        fake.broken = broken
        await self.play(song("one", "ytm"), song("two", "ytm"), song("three", "ytm"), song("four", "ytm"), song("file"), song("five", "ytm"))
        self.assertEqual((self.current(), self.daemon.player.playing), ("file", True))
        self.assertLessEqual(len([url for url in fake.played if url.startswith("https")]), 2)
        self.assertIn("pause", self.notices[0])
        fake.finish()
        await self.settle()
        self.assertFalse(self.daemon.player.playing, "the rest waits")
        self.assertEqual(self.current(), "file")

    async def test_bot_check_without_files_stays_at_the_song(self):
        fake = self.daemon.player.mpv
        fake.broken = lambda url: self.daemon.backoff.strike() or True
        await self.play(song("one", "ytm"), song("two", "ytm"), song("three", "ytm"))
        self.assertEqual((self.current(), self.daemon.player.playing), ("one", False))
        before = list(fake.played)
        await self.daemon.cmd_toggle()
        await self.settle()
        self.assertEqual(fake.played, before, "not asked again during the pause")

    async def test_unavailable_songs_are_skipped_until_three(self):
        fake = self.daemon.player.mpv
        fake.broken = lambda url: "gone" in url
        await self.play(song("gone1", "ytm"), song("good", "ytm"))
        self.assertEqual((self.current(), self.daemon.player.playing), ("good", True))
        fake.broken = lambda url: True
        fake.played.clear()
        await self.play(*[song(f"n{i}", "ytm") for i in range(6)])
        self.assertEqual((self.current(), self.daemon.player.playing), ("n0", False))
        self.assertLessEqual(len(fake.played), 4)

    async def test_a_stream_that_breaks_off_goes_on(self):
        fake = await self.play(song("one", "ytm"), song("two", "ytm"))
        fake.properties["time-pos"] = 90.0
        await self.daemon.player._read_position()
        fake.finish("eof")
        await self.settle()
        self.assertEqual((self.current(), fake.playlist[fake.at]["options"].get("start")), ("one", "90.0"))
        fake.finish("eof")  # Only once
        await self.settle()
        self.assertEqual(self.current(), "two")

    async def test_play_radio_over_rpc(self):
        found = await self.daemon.cmd_search_online("ferry")
        target = found[1]["id"]
        responses = []

        class StubWriter:
            def is_closing(self):
                return False
            def write(self, data):
                responses.append(json.loads(data.decode()))

        await self.daemon.answer(json.dumps({"id": 77, "cmd": "play_radio", "key": target}).encode(), StubWriter())
        await self.settle()
        for _ in range(50):
            if not self.daemon.radio_loading:
                break
            await asyncio.sleep(0.01)
        await self.settle()
        reply = next(msg for msg in responses if msg.get("id") == 77)
        self.assertTrue(reply["ok"], reply)
        self.assertEqual(self.current(), "Copper")
        self.assertEqual(titles(self.daemon.queue.entries), ["Copper", "Radio One", "Radio Two"])

    async def test_volume_clamps_and_persists(self):
        fake = await self.play(song("a"))
        self.assertEqual(await self.daemon.cmd_volume(by=-15), 85)
        self.assertEqual(fake.properties["volume"], 85)
        self.assertEqual(await self.daemon.cmd_volume(by=50), 100)
        self.assertEqual(await self.daemon.cmd_volume(level=-10), 0)
        self.assertEqual(await self.daemon.cmd_volume(level=70), 70)
        self.daemon.save()
        again = await self.start()
        self.assertEqual(again.event("state")["volume"], 70)

    async def test_sleep_timer_modes_and_end_of_song(self):
        fake = await self.play(*map(song, "abc"))
        self.assertEqual(fake.urls(), ["/music/a.mp3", "/music/b.mp3"])
        modes = [(await self.daemon.cmd_sleep())["mode"] for _ in range(5)]
        self.assertEqual(modes, ["15m", "30m", "60m", "song", ""])
        await self.daemon.cmd_sleep("song")
        await self.settle()
        self.assertEqual(fake.urls(), ["/music/a.mp3"], "end-of-song stops mpv from advancing automatically")
        fake.finish("eof")
        await self.settle()
        self.assertFalse(self.daemon.player.playing)
        self.assertEqual(self.daemon.sleep_mode, "")
        self.assertEqual(self.current(), "b")
        self.assertTrue(any("Sleep timer" in n for n in self.notices), self.notices)

    async def test_liked_playlist_persists_and_searches(self):
        found = await self.daemon.cmd_search_online("ferry")
        copper = found[1]
        res = await self.daemon.cmd_like(copper["id"])
        self.assertTrue(res["liked"])
        self.assertEqual([t["title"] for t in await self.daemon.cmd_playlist("liked")], ["Copper"])
        self.assertEqual([t["title"] for t in (await self.daemon.cmd_search("copper"))["playlists"]], ["Copper"])
        again = await self.start()
        self.assertEqual(again.event("playlists")["liked"]["count"], 1)
        self.assertIn(copper["id"], again.event("playlists")["likedIds"])
        res2 = await again.cmd_like(copper["id"])
        self.assertFalse(res2["liked"])
        self.assertEqual(again.event("playlists")["liked"]["count"], 0)

    async def test_cache_keep_saves_tagged_mp3(self):
        vid = "KEEPTEST123"
        staging = self.daemon.track_cache.staging_path(vid)
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "sine=duration=2", "-c:a", "libopus", str(staging)], check=True)
        track = {"id": f"y:{vid}", "video": vid, "title": "Saved Song", "artist": "Synth", "album": "Wave", "duration": 2, "thumb": ""}
        ok = await self.daemon.track_cache.commit(track, staging, played_to_eof=True)
        self.assertTrue(ok)
        res = await self.daemon.cmd_cache_keep(vid)
        saved = self.music / res["path"]
        self.addCleanup(lambda: saved.unlink(missing_ok=True))
        self.assertTrue(saved.exists())
        self.assertFalse(self.daemon.track_cache.has(vid))
        key = "f:" + res["path"]
        self.assertIn(key, self.daemon.library.tracks)
        indexed = self.daemon.library.tracks[key]
        self.assertEqual((indexed["title"], indexed["artist"], indexed["video"]), ("Saved Song", "Synth", vid))

    async def test_lyrics_opt_in_parse_and_cache(self):
        parsed = parse_lrc("[00:10.50][00:30.00]Chorus\n[00:02.00]First line\nnot a stamp")
        self.assertEqual(parsed, [{"time": 2.0, "text": "First line"}, {"time": 10.5, "text": "Chorus"}, {"time": 30.0, "text": "Chorus"}])
        calls = []

        def fake_fetch(title, artist, album, duration):
            calls.append((title, artist))
            return {"syncedLyrics": "[00:01.00]Line one\n[00:05.00]Line two", "plainLyrics": "Line one\nLine two"}

        daemon = await self.start(lyrics_fetcher=fake_fetch)
        res_off = await daemon.cmd_lyrics("f:Overgrown.mp3")
        self.assertEqual((res_off["enabled"], res_off["status"], calls), (False, "disabled", []))
        self.assertTrue(await daemon.cmd_lyrics_enable(True))
        res_on = await daemon.cmd_lyrics("f:Overgrown.mp3")
        self.assertEqual(res_on["status"], "ok")
        self.assertEqual([line["text"] for line in res_on["synced"]], ["Line one", "Line two"])
        self.assertEqual(len(calls), 1)
        # Cached on disk, so second call does not hit network
        res_cached = await daemon.cmd_lyrics("f:Overgrown.mp3")
        self.assertEqual(res_cached["status"], "ok")
        self.assertEqual(len(calls), 1)


class Server(unittest.TestCase):
    """The real program and its socket."""

    def test_start_talk_and_stop(self):
        with tempfile.TemporaryDirectory(prefix="musicd-server-") as folder:
            environment = {**os.environ, "MUSICD_NO_SYSTEMD": "1", "MUSICD_FOLDER": folder, "MUSICD_MPV": "no-such-mpv",
                           **{name: folder for name in ("XDG_RUNTIME_DIR", "XDG_STATE_HOME", "XDG_CACHE_HOME")}}
            start = [sys.executable, str(ROOT / "scripts/music/musicd.py"), "--start"]
            subprocess.run(start, env=environment, check=True, timeout=10)
            path = Path(folder, "bogo-music/music.sock")

            async def talk():
                for _ in range(100):
                    try:
                        reader, writer = await asyncio.open_unix_connection(path)
                        break
                    except OSError:
                        await asyncio.sleep(0.05)
                subprocess.run(start, env=environment, check=True, timeout=10)  # Starting it twice is fine
                messages = [json.loads(await reader.readline()) for _ in range(5)]
                self.assertEqual({message["event"] for message in messages}, {"state", "queue", "playlists", "cached", "library"})
                self.assertIn("mpv", next(message for message in messages if message["event"] == "state")["missing"])

                async def ask(line):
                    writer.write(line + b"\n")
                    while True:
                        answer = json.loads(await asyncio.wait_for(reader.readline(), 5))
                        if "ok" in answer:
                            return answer
                self.assertEqual(await ask(b'{"id": 1, "cmd": "search", "query": "x"}'), {"id": 1, "ok": True, "result": {"local": [], "cached": [], "playlists": []}})
                for bad in (b"nonsense", b'{"id": 2, "cmd": "nothing"}', b'[]', b'{"id": 3, "cmd": "jump"}'):
                    self.assertFalse((await ask(bad))["ok"])
                self.assertTrue((await ask(b'{"id": 4, "cmd": "quit"}'))["ok"])
                while await reader.readline():
                    pass
            asyncio.run(talk())
            self.assertEqual(Path(folder, "bogo-music").stat().st_mode & 0o777, 0o700)
            for _ in range(60):
                if not path.exists():
                    break
                time.sleep(0.05)
            self.assertFalse(path.exists())


class TrackCacheTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.folder = Path(tempfile.mkdtemp(prefix="music-cache-"))
        self.addCleanup(shutil.rmtree, self.folder)

    async def test_commit_lru_search_and_remove(self):
        cache = TrackCache(self.folder, max_bytes=12000)
        for i, title in enumerate(("Alpha Wave", "Beta Drift", "Gamma Pulse")):
            vid = f"VID0000000{i}"
            staging = cache.staging_path(vid)
            staging.write_bytes(b"x" * 5000)
            ok = await cache.commit({"id": f"y:{vid}", "video": vid, "title": title, "artist": "Band", "duration": 180}, staging, played_to_eof=True)
            self.assertTrue(ok)
        # 12000 byte cap keeps only the 2 most recent 5000-byte tracks
        self.assertEqual([t["title"] for t in cache.tracks()], ["Gamma Pulse", "Beta Drift"])
        self.assertFalse(cache.has("VID00000000"))
        self.assertEqual(cache.total_bytes(), 10000)
        self.assertEqual([t["title"] for t in cache.search(["beta"])], ["Beta Drift"])
        self.assertTrue(cache.remove("VID00000001"))
        self.assertEqual([t["title"] for t in cache.tracks()], ["Gamma Pulse"])


if __name__ == "__main__":
    unittest.main()
