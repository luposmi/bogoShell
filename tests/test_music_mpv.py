#!/usr/bin/env python3
"""Checks the music daemon with the real mpv, silently. Skipped without mpv.

Run: python3 tests/test_music_mpv.py            # made-up files and a stand-in for yt-dlp
     python3 tests/test_music_mpv.py --online   # also searches and plays one song from YouTube Music, anonymously
"""

from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts/music"))
from mpv import mpris_plugin


class Quiet(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


class Client:
    def __init__(self, path):
        end = time.monotonic() + 10
        while True:
            try:
                self.socket = socket.socket(socket.AF_UNIX)
                self.socket.connect(str(path))
                break
            except OSError:
                if time.monotonic() > end:
                    raise
                time.sleep(0.05)
        self.socket.settimeout(0.1)
        self.buffer = b""
        self.last, self.notices, self.answers = {}, [], {}
        self.ids = 0

    def read(self):
        try:
            data = self.socket.recv(1 << 20)
        except TimeoutError:
            return
        assert data, "The daemon is gone"
        *lines, self.buffer = (self.buffer + data).split(b"\n")
        for message in map(json.loads, lines):
            if "ok" in message:
                self.answers[message["id"]] = message
            elif message["event"] == "notice":
                self.notices.append(message["text"])
            else:
                self.last[message["event"]] = message

    def wait(self, what, condition, seconds=10):
        end = time.monotonic() + seconds
        while True:
            result = condition()
            if result:
                return result
            assert time.monotonic() < end, f"Timed out: {what}\n{self.last.get('state')}\n{self.notices}"
            self.read()

    def ask(self, cmd, seconds=30, **values):
        self.ids += 1
        number = self.ids
        self.socket.sendall(json.dumps({"id": number, "cmd": cmd, **values}).encode() + b"\n")
        answer = self.wait(cmd, lambda: self.answers.get(number), seconds)
        assert answer["ok"], answer
        return answer["result"]

    @property
    def state(self):
        return self.last["state"]

    @property
    def title(self):
        queue = self.last["queue"]
        return next((entry["title"] for entry in queue["entries"] if entry["uid"] == queue["current"] == self.state["current"]), None)


def main():
    if not shutil.which(os.environ.get("MUSICD_MPV", "mpv")):
        return print("SKIP: mpv is not installed")
    if "MUSIC_TEST_BUS" not in os.environ and shutil.which("dbus-run-session"):  # Its player must not show up on the desktop
        os.environ["MUSIC_TEST_BUS"] = "1"
        os.execvp("dbus-run-session", ["dbus-run-session", "--", sys.executable, *sys.argv])
    with_keys = "MUSIC_TEST_BUS" in os.environ and mpris_plugin() and shutil.which("playerctl")
    online = "--online" in sys.argv
    with tempfile.TemporaryDirectory(prefix="music-mpv-") as folder:
        work = Path(folder)
        music = work / "Music"
        music.mkdir()
        for i, name in enumerate(("One", "Two", "Three", "Stream")):
            target = music / f"{name}.mp3" if name != "Stream" else work / "stream.mp3"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"sine=frequency={300 + i * 100}:duration=4",
                            "-metadata", f"title={name}", "-metadata", "artist=Band", str(target)], check=True)
        server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Quiet, directory=folder))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        # Answers like yt-dlp, with a stream from here
        fake = work / "yt-dlp"
        fake.write_text(f"""#!/bin/sh
echo "$*" >> {work}/calls
[ -e {work}/refuse ] && {{ echo "ERROR: Sign in to confirm you’re not a bot" >&2; exit 1; }}
echo '{{"id": "x", "title": "Stream", "extractor": "youtube", "webpage_url": "https://www.youtube.com/watch?v=x", "url": "http://127.0.0.1:{server.server_port}/stream.mp3", "duration": 4, "acodec": "mp3", "vcodec": "none", "format_id": "1", "protocol": "http"}}'
""")
        fake.chmod(0o755)
        environment = {**os.environ, "MUSICD_FOLDER": str(music), "MUSICD_MPV_ARGS": "--ao=null", **({} if with_keys else {"MUSICD_MPRIS": ""}),
                       **{name: str(work / name.lower()) for name in ("XDG_RUNTIME_DIR", "XDG_STATE_HOME", "XDG_CACHE_HOME")}}
        if not online:
            environment["MUSICD_YTDLP"] = str(fake)
        for name in ("XDG_RUNTIME_DIR", "XDG_STATE_HOME", "XDG_CACHE_HOME"):
            Path(environment[name]).mkdir()
        # Streams for the offline part come from a saved playlist
        (work / "xdg_state_home/bogo-music").mkdir()
        videos = [{"id": f"y:AAAAAAAAAA{i}", "source": "ytm", "video": f"AAAAAAAAAA{i}", "title": f"Online {i}", "artist": "Band", "album": "", "duration": 4, "thumb": ""}
                  for i in range(3)]
        (work / "xdg_state_home/bogo-music/playlists.json").write_text(json.dumps(
            [{"id": "PLabcdefghijk", "title": "List", "author": "", "thumb": "", "fetched": time.time(), "tracks": videos}]))
        daemon = subprocess.Popen([sys.executable, str(ROOT / "scripts/music/musicd.py")], env=environment)
        try:
            client = Client(work / "xdg_runtime_dir/bogo-music/music.sock")
            client.wait("index", lambda: client.last.get("library", {}).get("songs") == 3)
            files = [f"f:{name}.mp3" for name in ("One", "Two", "Three")]
            client.ask("play", ids=[*files, *(track["id"] for track in videos)], start=0)
            client.wait("the first song", lambda: client.state["playing"] and not client.state["loading"])
            assert client.title == "One", client.title
            client.ask("next")
            client.wait("the second song", lambda: client.title == "Two" and not client.state["loading"])
            client.ask("seek", to=2.5)
            client.wait("the third song by itself", lambda: client.title == "Three" and not client.state["loading"])
            print("PASS: play, next and going on by itself")
            client.ask("toggle")
            client.wait("pause", lambda: not client.state["playing"])
            client.ask("toggle")
            if not online:
                client.wait("a stream after the files", lambda: client.title == "Online 0" and client.state["playing"] and not client.state["loading"])
                call = (work / "calls").read_text().splitlines()[0]
                assert "--ignore-config --no-cookies --no-cookies-from-browser" in call, call
                client.ask("repeat", repeat="one")
                client.ask("seek", to=3)
                time.sleep(2)
                client.read()
                assert client.title == "Online 0" and client.state["playing"], client.state
                client.ask("repeat", repeat="off")
                print("PASS: streams through the anonymous yt-dlp, and repeat one")
                (work / "refuse").touch()
                client.ask("play", ids=["y:AAAAAAAAAA2", "y:AAAAAAAAAA1", files[1], "y:AAAAAAAAAA0"], start=0)
                client.wait("the file after refused streams", lambda: client.title == "Two" and not client.state["loading"])
                assert client.state["blockedUntil"] > time.time() and any("pause" in notice for notice in client.notices), client.notices
                client.wait("the end", lambda: not client.state["playing"])
                print("PASS: a bot check pauses YouTube, and files go on")
            else:
                found = client.ask("search_online", query="Kevin MacLeod Carefree")
                assert found, "Nothing found"
                client.ask("play_next", ids=[found[0]["id"]])
                client.wait("a song from YouTube Music", lambda: client.title == found[0]["title"] and not client.state["loading"] and client.state["playing"], 60)
                client.wait("its sound", lambda: client.last.get("position", {}).get("position", 0) > 3, 30)
                print(f"PASS: searched and played “{found[0]['title']}” anonymously")
            client.ask("play", ids=files, start=1)
            client.wait("playing", lambda: client.title == "Two" and client.state["playing"] and not client.state["loading"])
            player = client.state["mpv"]
            if with_keys:
                def keys(*arguments):
                    return subprocess.run(["playerctl", "-p", "mpv", *arguments], capture_output=True, text=True, check=True).stdout.strip()
                time.sleep(0.3)
                assert keys("metadata", "title") == "Two", keys("metadata", "title")
                keys("next")
                client.wait("the next media key", lambda: client.title == "Three" and not client.state["loading"])
                keys("previous")
                client.wait("the previous media key", lambda: client.title == "Two" and not client.state["loading"])
                keys("pause")
                client.wait("the pause media key", lambda: not client.state["playing"])
                print("PASS: media keys move through the queue")
            daemon.terminate()
            assert daemon.wait(10) == 0
            assert not Path(f"/proc/{player}").exists(), "mpv is still there"
            saved = json.loads((work / "xdg_state_home/bogo-music/state.json").read_text())
            assert saved["queue"]["index"] == 1 and len(saved["queue"]["tracks"]) == 3
            print("PASS: ends cleanly and keeps the queue")
        finally:
            if daemon.poll() is None:
                daemon.terminate()
                daemon.wait(10)


if __name__ == "__main__":
    main()
