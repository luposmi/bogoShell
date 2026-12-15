#!/usr/bin/env python3
"""Drive the night light panel by keyboard (night-light.qml).

Run: python3 tests/test_night_light_ui.py [screenshot-dir]
Config goes to temporary XDG directories. Keys only act on "Automatic" and "Intensity"; the test
refuses to run while night light is on, since changing the intensity would then reach the screen.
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
    with tempfile.TemporaryDirectory(prefix="night-light-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "night-light.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        screenshots = Path(sys.argv[1]) if len(sys.argv) > 1 else work
        screenshots.mkdir(parents=True, exist_ok=True)
        environment["TEST_OUT_DIR"] = str(screenshots)
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=60)
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output
        print(next(line for line in output.splitlines() if "PASS:" in line).split("PASS: ", 1)[1])


if __name__ == "__main__":
    main()
