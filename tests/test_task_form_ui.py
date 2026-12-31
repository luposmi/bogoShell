#!/usr/bin/env python3
"""Edit tasks in the task menu with the real Taskwarrior and a throwaway database.

Run: python3 tests/nested.py exec python3 tests/test_task_form_ui.py
Opens a temporary popup briefly. Personal tasks and settings are not changed.
"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    if not os.environ.get("WAYLAND_DISPLAY"):
        raise SystemExit("This UI check requires an active Wayland desktop.")
    if not shutil.which("task"):
        print("SKIP: Taskwarrior is not installed")
        return
    with tempfile.TemporaryDirectory(prefix="task-form-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(Path(__file__).with_name("task-form.qml"), work / "shell.qml")
        (work / "taskrc").write_text(f"data.location={work / 'tasks'}\nconfirmation=off\n")
        environment = {**os.environ, "TASKRC": str(work / "taskrc"), "TASKDATA": str(work / "tasks")}
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        for arguments in (["Alpha", "project:work", "due:eod+3d", "priority:H"], ["Beta", "project:home", "due:eod+60d"],
                          ["Gamma"], ["Delta", "depends:3"]):
            subprocess.run(["task", "rc.verbose=nothing", "add", *arguments], env=environment, check=True,
                           stdin=subprocess.DEVNULL, timeout=10)
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=30)
        output = result.stdout + result.stderr
        assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
        assert "TypeError" not in output and "Binding loop" not in output, output
        print("PASS: task fields, repeats and undo with the real Taskwarrior")


if __name__ == "__main__":
    main()
