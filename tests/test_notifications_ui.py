#!/usr/bin/env python3
"""Check the sidebar's notifications (modules/common/widgets/NotificationTimeGroup.qml) with saved messages.

Run: python3 tests/test_notifications_ui.py
A list shows for a few seconds without keyboard focus. Do not move the mouse over it meanwhile. The messages
are made up; config and cache go to temporary XDG directories.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
TESTS = Path(__file__).resolve().parent


def messages():
    """The oldest first, as the shell saves them."""
    texts = ([("notify-send", title, "1") for title in ("Script", "Other script", "Script")]
             + [("Power", "Battery", "critical")] * 2
             + [("Builds", "Failed", "1")] + [("Builds", "Done", "1")] * 50
             + [("Mail", title, "1") for title in ("First", "Second", "Third")])
    start = time.time() * 1000 - 60000 * len(texts)
    return [{"notificationId": i + 1, "actions": [], "appIcon": "", "appName": app, "body": f"Text of {title}",
             "image": "", "summary": title, "time": start + 60000 * i, "urgency": urgency}
            for i, (app, title, urgency) in enumerate(texts)]


def main():
    if not os.environ.get("WAYLAND_DISPLAY") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise SystemExit("This UI check requires an active Hyprland session.")
    with tempfile.TemporaryDirectory(prefix="notifications-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "notifications.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        saved = work / "cache/quickshell/notifications/notifications.json"
        saved.parent.mkdir(parents=True)
        saved.write_text(json.dumps(messages()))
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=60)
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output
        assert [n["summary"] for n in json.loads(saved.read_text())] == ["Script", "Other script", "Script", "Failed"]
        print(next(line for line in output.splitlines() if "PASS:" in line).split("PASS: ", 1)[1])


if __name__ == "__main__":
    main()
