#!/usr/bin/env python3
"""Headless test for the ScriptModel workaround in modules/common/functions/stable_entries.js.

Run: python3 tests/test_stable_entries.py
Requires Quickshell and Qt's offscreen platform plugin. It also says whether the installed Quickshell
still has the bug; once it does not, the workaround can be removed (see README.md).
"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    with tempfile.TemporaryDirectory(prefix="stable-entries-") as temporary:
        work = Path(temporary)
        (work / "modules").symlink_to(ROOT / "modules")
        shutil.copy(Path(__file__).with_name("stable-entries.qml"), work / "shell.qml")
        (work / "runtime").mkdir(mode=0o700)
        environment = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "XDG_RUNTIME_DIR": str(work / "runtime")}
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=60)
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output
        print("PASS: ScriptModel rows keep their types with reused entries")
        print(next(line.split("CONTROL: ", 1)[1] for line in output.splitlines() if "CONTROL: " in line))


if __name__ == "__main__":
    main()
