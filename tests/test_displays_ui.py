#!/usr/bin/env python3
"""Run the displays widget against a virtual monitor and drive it by keyboard.

Run: python3 tests/test_displays_ui.py [screenshot-dir]
Adds the headless output BOGOTEST-1 right of the real monitors for the test and removes it after.
Only that monitor is changed; profiles go to a temporary directory. Its monitor rule stays in
Hyprland until the next config reload (it only matches BOGOTEST-1).
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
TESTS = Path(__file__).resolve().parent
NAME = "BOGOTEST-1"


def hyprctl(*args):
    return subprocess.run(["hyprctl", *args], capture_output=True, text=True, check=True).stdout


def main():
    if not os.environ.get("WAYLAND_DISPLAY") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise SystemExit("This UI check requires an active Hyprland session.")
    monitors = json.loads(hyprctl("-j", "monitors", "all"))
    right = max(m["x"] + round((m["height"] if m["transform"] % 2 else m["width"]) / m["scale"]) for m in monitors if not m["disabled"])
    hyprctl("repl", f'hl.monitor({{ output = "{NAME}", mode = "1280x720@60", position = "{right}x0", scale = 1, '
                    f'transform = 0, disabled = false, mirror = "" }}) return "ok"')
    hyprctl("output", "create", "headless", NAME)
    try:
        time.sleep(1)
        with tempfile.TemporaryDirectory(prefix="displays-ui-") as temporary:
            work = Path(temporary)
            for name in ("modules", "services", "scripts", "GlobalStates.qml"):
                (work / name).symlink_to(ROOT / name)
            shutil.copy(TESTS / "displays.qml", work / "shell.qml")
            environment = dict(os.environ)
            for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                              ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
                (work / name).mkdir()
                environment[key] = str(work / name)
            screenshots = Path(sys.argv[1]) if len(sys.argv) > 1 else work
            screenshots.mkdir(parents=True, exist_ok=True)
            environment["TEST_OUT_DIR"] = str(screenshots)
            result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                    env=environment, capture_output=True, text=True, timeout=120)
            output = result.stdout + result.stderr
            assert "PASS:" in output and "FAIL:" not in output, output
            profiles = list((work / "state").rglob("monitor-profiles.json"))
            assert profiles and json.loads(profiles[0].read_text()), "the kept layout is saved"
            print(next(line for line in output.splitlines() if "PASS:" in line).split("PASS: ", 1)[1])
    finally:
        hyprctl("output", "remove", NAME)


if __name__ == "__main__":
    main()
