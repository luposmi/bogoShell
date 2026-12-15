#!/usr/bin/env python3
"""Run the overview on the live Hyprland session's windows and walk through them with H/J/K/L.

Run: python3 tests/test_overview_ui.py [screenshot-dir] [keys]
Only selection keys are pressed: no window is focused, moved or closed. The overview shows for a few
seconds as an overlay without keyboard focus.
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
    with tempfile.TemporaryDirectory(prefix="overview-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "overview.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        screenshots = Path(sys.argv[1]) if len(sys.argv) > 1 else work
        screenshots.mkdir(parents=True, exist_ok=True)
        environment.update(TEST_OUT_DIR=str(screenshots), TEST_KEYS=sys.argv[2] if len(sys.argv) > 2 else "llllllhhhhhhjjjjkkkkljlkh")
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=90)
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output
        print(next(line for line in output.splitlines() if "TRACE:" in line).split("TRACE: ", 1)[1])
        print("PASS: overview (windows stay in their tiles, hidden counts, selection scrolled into view)")


if __name__ == "__main__":
    main()
