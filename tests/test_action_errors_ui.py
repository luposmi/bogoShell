#!/usr/bin/env python3
"""Test the notifications for failed task and network actions (services/ActionErrors.qml).

Run: python3 tests/test_action_errors_ui.py
Requires an active Wayland desktop, but opens no window. task, nmcli and notify-send are stand-ins: nothing
real is changed and no notification is shown.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

TASK = '''#!/bin/sh
case "$*" in
    *export) echo "[]" ;;
    *add*) printf "Configuration override\\n'someday' is not a <date>.\\n" >&2; exit 2 ;;
esac
'''
NMCLI = '''#!/bin/sh
case "$*" in
    "radio wifi "*) echo "Error: Not authorized to turn Wi-Fi on." >&2; exit 4 ;;
    *"NAME,UUID,TYPE"*) echo "Work:vpn-uuid:vpn:no:no::" ;;
    *monitor*) exec sleep 20 ;;
    *modify*) echo "Error: Connection activation failed: The VPN service timed out." >&2; exit 4 ;;
esac
'''
NOTIFY = '''#!/usr/bin/python3
import json, os, sys
with open(os.environ["TEST_NOTIFICATIONS"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
'''


def main():
    if not os.environ.get("WAYLAND_DISPLAY"):
        raise SystemExit("This UI check requires an active Wayland desktop.")
    with tempfile.TemporaryDirectory(prefix="action-errors-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(Path(__file__).with_name("action-errors.qml"), work / "shell.qml")
        (work / "bin").mkdir()
        for name, text in (("task", TASK), ("nmcli", NMCLI), ("notify-send", NOTIFY)):
            (work / "bin" / name).write_text(text)
            (work / "bin" / name).chmod(0o755)
        environment = {**os.environ, "PATH": str(work / "bin") + os.pathsep + os.environ["PATH"],
                       "TEST_NOTIFICATIONS": str(work / "notifications")}
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=30)
        output = result.stdout + result.stderr
        assert "PASS" in output, output
        shown = [json.loads(line) for line in (work / "notifications").read_text().splitlines()]
        wifi = ["-a", "Network", "--", "Could not turn on Wi-Fi", "Not authorized to turn Wi-Fi on."]
        expected = [
            ["-a", "Tasks", "--", "Could not add “Buy <b>milk</b>”", "&#39;someday&#39; is not a &lt;date&gt;."],
            ["-a", "Network", "--", "VPN “Work” failed", "The VPN service timed out."],
            wifi, wifi,
        ]
        normal = lambda entries: sorted(json.dumps(entry).replace("&#39;", "'") for entry in entries)
        assert normal(shown) == normal(expected), json.dumps(shown, indent=1, ensure_ascii=False)
        print("PASS: failed actions are shown once, and not while their menu is open")


if __name__ == "__main__":
    main()
