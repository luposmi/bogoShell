#!/usr/bin/env python3
"""Run the music player's keyboard and mouse checks with made-up music.

Run: python3 tests/nested.py exec python3 tests/test_music_player_ui.py   (not on the desktop: it opens the player)
Nothing is played, and nothing is asked of YouTube: mpv and ytmusicapi are stand-ins.
"""

import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

YTMUSICAPI = '''
import os
class YTMusic:
    def __init__(self):
        pass
    def log(self, *call):
        with open(os.environ["TEST_YTM_LOG"], "a") as log:
            log.write(" ".join(call) + "\\n")
    def song(self, number, title, artist, length):
        return {"videoId": f"AAAAAAAAAA{number}", "title": title, "artists": [{"name": artist}], "duration_seconds": length, "thumbnails": []}
    def search(self, query, filter, limit):
        self.log("search", query)
        return [self.song(1, "Night Ferry", "Tarn", 2), self.song(4, "Night Online", "Glass", 190)]
    def get_playlist(self, key, limit):
        self.log("playlist", key)
        return {"title": "Late Drive", "author": {"name": "Somebody"}, "thumbnails": [],
                "tracks": [self.song(1, "Night Ferry", "Tarn", 2), self.song(5, "Night Radio", "Ebba", 200), self.song(6, "Copper", "Glass", 210)]}
    def get_watch_playlist(self, videoId, radio=False, limit=25):
        self.log("radio", videoId)
        return {"tracks": [self.song(4, "Night Online", "Glass", 190), self.song(7, "Radio One", "Halden", 180), self.song(8, "Radio Two", "Mio", 205)]}
'''


def main():
    if not os.environ.get("WAYLAND_DISPLAY"):
        raise SystemExit("This UI check requires an active Wayland desktop.")
    with tempfile.TemporaryDirectory(prefix="music-player-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(Path(__file__).with_name("music-player.qml"), work / "shell.qml")
        (work / "python").mkdir()
        (work / "python/ytmusicapi.py").write_text(YTMUSICAPI)
        music = work / "Music"
        processes = []
        for folder, title, artist, video in (("Ferry", "Night Ferry", "Tarn", "AAAAAAAAAA1"), ("Ferry", "Anchor", "Tarn", ""), ("Garden", "Overgrown", "Ida", ""), ("Garden", "Night Garden", "Ida", "")):
            (music / folder).mkdir(parents=True, exist_ok=True)
            processes.append(subprocess.Popen(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "sine=duration=2", "-metadata", f"title={title}", "-metadata", f"artist={artist}",
                                               "-metadata", f"purl=https://www.youtube.com/watch?v={video}", str(music / folder / f"{title}.mp3")]))
        assert not any(process.wait() for process in processes)
        environment = {**os.environ, "PYTHONPATH": str(work / "python"), "TEST_YTM_LOG": str(work / "ytm.log"), "MUSICD_NO_SYSTEMD": "1", "MUSICD_RUNTIME": str(work / "run"), "MUSICD_FOLDER": str(music),
                       "MUSICD_MPV": str(ROOT / "tests/fake_mpv.py"), "MUSICD_MPRIS": "/dev/null"}
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"), ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        try:
            result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"], env=environment, capture_output=True, text=True, timeout=60)
            output = result.stdout + result.stderr
            assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
            mistakes = [line for line in output.splitlines() if "musicPlayer/" in line or "services/Music.qml" in line]
            assert not mistakes, "\n".join(mistakes)
            assert (work / "ytm.log").read_text().splitlines() == ["search night", "radio AAAAAAAAAA4", "radio AAAAAAAAAA1", "playlist PLabcdefghijk", "radio AAAAAAAAAA5"], (work / "ytm.log").read_text()
            assert (work / "run/music.sock").exists(), "the music goes on without the shell"
        finally:  # The daemon outlives the shell, as it should
            if (work / "run/music.sock").exists():
                with socket.socket(socket.AF_UNIX) as daemon:
                    daemon.connect(str(work / "run/music.sock"))
                    daemon.sendall(b'{"id": 1, "cmd": "quit"}\n')
                    while daemon.recv(65536):
                        pass
        print("PASS: / search with YT recommendation, Tab autoplay toggle in search, Cached view, playlists, grouping, queue keys, clicks and focus")


if __name__ == "__main__":
    main()
