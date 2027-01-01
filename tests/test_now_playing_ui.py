#!/usr/bin/env python3
"""Exercise now playing with a simulated Music queue in nested Hyprland.

python3 tests/nested.py exec python3 -B tests/test_now_playing_ui.py
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[1]


def main():
    if not Path(os.environ.get("XDG_RUNTIME_DIR", "")).match("/tmp/bogo-*/run"):
        raise SystemExit("Run through tests/nested.py exec, never on the desktop.")
    with tempfile.TemporaryDirectory(prefix="now-playing-") as temp:
        work = Path(temp)
        for name in ("modules", "services", "scripts", "assets", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(ROOT / "tests/now-playing.qml", work / "shell.qml")
        env = dict(os.environ)
        for name in ("config", "cache", "state", "data"):
            (work / name).mkdir()
            env[f"XDG_{name.upper()}_HOME"] = str(work / name)
        states = work / "state/quickshell/states.json"
        states.parent.mkdir(parents=True)
        states.write_text("{}")
        saved = work / "cache/quickshell/notifications/notifications.json"
        saved.parent.mkdir(parents=True)
        saved.write_text(json.dumps([dict(notificationId=1, actions=[], appIcon="", appName="Mail",
                                          body="Hello", image="", summary="Inbox", time=1700000000000, urgency="1")]))
        cover = work / "cover.svg"
        cover.write_text('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
                         '<rect width="64" height="64" fill="#ed6040"/></svg>')
        env["TEST_COVER"] = str(cover)
        env["MUSICD_RUNTIME"] = str(work)
        if shutil.which("mpv") and Path("/usr/lib/mpv-mpris/mpris.so").exists():
            audio = work / "fallback.wav"
            with wave.open(str(audio), "wb") as stream:
                stream.setparams((1, 2, 8000, 0, "NONE", ""))
                stream.writeframes(bytes(16000 * 20))
            env["TEST_AUDIO"] = str(audio)
        # Never contact a real planner, even on a manual refresh.
        curl = work / "curl"
        curl.write_text("#!/bin/sh\nexit 22\n")
        curl.chmod(0o755)
        env["PATH"] = str(work) + os.pathsep + env["PATH"]
        result = subprocess.run(["qs", "-p", str(work), "--no-color"], env=env,
                                capture_output=True, text=True, timeout=40)
        output = result.stdout + result.stderr
        assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
        for line in output.splitlines():
            if any(name in line for name in ("NowPlaying", "VerticalMedia.qml", "now-playing.qml",
                                             "NotificationList.qml", "CenterWidgetGroup.qml", "SidebarRightContent.qml")):
                assert "WARN" not in line and "ERROR" not in line, output
        print(next(line for line in output.splitlines() if "PASS:" in line))


if __name__ == "__main__":
    main()
