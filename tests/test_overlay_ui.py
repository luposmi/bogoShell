#!/usr/bin/env python3
"""Run the Super+G overlay with all widgets on live data and drive it by keyboard.

Run: python3 tests/test_overlay_ui.py [screenshot-dir]
Nothing is changed: no process is ended, no clipboard entry deleted or copied, the power profile is
not touched, and the overlay's state goes to a temporary directory. The overlay shows for a few
seconds without keyboard focus; clicks go through it.

Run: python3 tests/nested.py exec python3 tests/test_overlay_ui.py --lifecycle
This separate check takes keyboard focus and opens two test windows in the isolated compositor.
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
    lifecycle = sys.argv[1:] == ["--lifecycle"]
    if lifecycle and not Path(os.environ["XDG_RUNTIME_DIR"]).match("/tmp/bogo-*/run"):
        raise SystemExit("Run --lifecycle through tests/nested.py exec.")
    with tempfile.TemporaryDirectory(prefix="overlay-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / ("overlay-lifecycle.qml" if lifecycle else "overlay.qml"), work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        # The real clipboard history, only listed (the test never deletes or copies an entry)
        cliphist = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "cliphist"
        if not lifecycle and cliphist.exists():
            (work / "cache" / "cliphist").symlink_to(cliphist)
        screenshots = Path(sys.argv[1]) if not lifecycle and len(sys.argv) > 1 else work
        screenshots.mkdir(parents=True, exist_ok=True)
        environment["TEST_OUT_DIR"] = str(screenshots)
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=90)
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output
        print(next(line for line in output.splitlines() if "PASS:" in line))


if __name__ == "__main__":
    main()
