#!/usr/bin/env python3
"""Headless test for modules/common/functions/window_cover.js: whether windows hide the wallpaper.

Run: python3 tests/test_window_cover.py
Requires Quickshell and Qt's offscreen platform plugin.
"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    with tempfile.TemporaryDirectory(prefix="window-cover-") as temporary:
        work = Path(temporary)
        (work / "modules").symlink_to(ROOT / "modules")
        shutil.copy(Path(__file__).with_name("window-cover.qml"), work / "shell.qml")
        (work / "runtime").mkdir(mode=0o700)
        environment = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "XDG_RUNTIME_DIR": str(work / "runtime")}
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=15)
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output
        print("PASS: windows that hide the wallpaper, and gaps that show it")


if __name__ == "__main__":
    main()
