#!/usr/bin/env python3
"""Check the live timer notification in the right sidebar's notifications panel.

Run inside nested Hyprland:
    python3 tests/nested.py exec python3 tests/test_timer_notification_ui.py
"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TESTS = Path(__file__).resolve().parent


def main():
    if not os.environ.get("WAYLAND_DISPLAY") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise SystemExit("This UI check requires an active Hyprland session.")
    with tempfile.TemporaryDirectory(prefix="timer-notif-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "timer-notification.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        states = work / "state/quickshell/states.json"
        states.parent.mkdir(parents=True)
        states.write_text("{}")
        saved = work / "cache/quickshell/notifications/notifications.json"
        saved.parent.mkdir(parents=True)
        saved.write_text('[{"notificationId": 1, "actions": [], "appIcon": "", "appName": "Mail", "body": "Hello", "image": "", "summary": "Inbox", "time": 1700000000000, "urgency": "1"}]')
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=45)
        output = result.stdout + result.stderr
        assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
        print(next(line for line in output.splitlines() if "PASS:" in line).split("PASS: ", 1)[1])


if __name__ == "__main__":
    main()
