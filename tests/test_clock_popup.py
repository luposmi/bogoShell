#!/usr/bin/env python3
"""Run popup keyboard checks on an active Wayland desktop with fake task data.

Run: python3 tests/test_clock_popup.py
Opens a temporary popup briefly. Personal tasks and settings are not changed.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from test_taskwarrior import FIXTURE, ROOT


def main():
    if not os.environ.get("WAYLAND_DISPLAY"):
        raise SystemExit("This UI check requires an active Wayland desktop.")
    with tempfile.TemporaryDirectory(prefix="clock-popup-ui-") as temporary:
        work = Path(temporary)
        source = ROOT
        for name in ("modules", "services", "GlobalStates.qml"):
            (work / name).symlink_to(source / name)
        shutil.copy(Path(__file__).with_name("taskwarrior-popup.qml"), work / "shell.qml")
        (work / "bin").mkdir()
        fake_task = work / "bin/task"
        fake_task.write_text(FIXTURE)
        fake_task.chmod(0o755)
        tasks = [
            {"uuid": f"{letter * 8}-{letter * 4}-{letter * 4}-{letter * 4}-{letter * 12}",
             "id": index, "description": "ddd dddd ddddd ddd dddd ddd dddd" if letter == "d" else letter, "urgency": 1,
             **({"start": "20261128T100000Z"} if letter == "c" else {}),
             **({"project": "server"} if letter == "a" else {}),
             **({"tags": ["long-tag-for-checking"]} if letter == "b" else {})}
            for index, letter in enumerate("abcd", start=1)
        ]
        completed = [
            {"uuid": f"11111111-1111-1111-1111-{i:012d}",
             "id": 0, "description": f"done-{i:02d}", "status": "completed",
             "project": "archive", "end": f"202611{i:02d}T120000Z", "urgency": 0}
            for i in range(1, 18)
        ]
        # Store unsorted to verify newest-first sorting and 15-item cap.
        (work / "state.json").write_text(json.dumps({"tasks": tasks + completed[::2] + completed[1::2], "extra_projects": ["home", "server.ha", "uni"]}))
        environment = {**os.environ, "TEST_TASK_DIR": str(work),
                       "PATH": str(work / "bin") + os.pathsep + os.environ["PATH"]}
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=30)
        output = result.stdout + result.stderr
        assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
        assert not (work / "collision").exists(), "Task commands overlapped"
        print("PASS: popup focus, keyboard navigation, search, selection stays on its row after start/stop, completion, and the calendar's keys")


if __name__ == "__main__":
    main()
