#!/usr/bin/env python3
"""Run the Super+G overlay with all widgets on live data and drive it by keyboard.

Run: python3 tests/test_overlay_ui.py [screenshot-dir]
Nothing is changed: no process is ended, no clipboard entry deleted or copied, the power profile is
not touched, and the overlay's state goes to a temporary directory. The overlay shows for a few
seconds without keyboard focus; clicks go through it.
"""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TESTS = Path(__file__).resolve().parent


def main():
    if not os.environ.get("WAYLAND_DISPLAY") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise SystemExit("This UI check requires an active Hyprland session.")
    with tempfile.TemporaryDirectory(prefix="overlay-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "overlay.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        # The real clipboard history, only listed (the test never deletes or copies an entry)
        cliphist = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "cliphist"
        if cliphist.exists():
            (work / "cache" / "cliphist").symlink_to(cliphist)
        screenshots = Path(sys.argv[1]) if len(sys.argv) > 1 else work
        screenshots.mkdir(parents=True, exist_ok=True)
        environment["TEST_OUT_DIR"] = str(screenshots)
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=90)
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output
        print("PASS: overlay keyboard, task killer, clipboard and sensors")


if __name__ == "__main__":
    main()
