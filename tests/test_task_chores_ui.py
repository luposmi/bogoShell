#!/usr/bin/env python3
"""Projects and repeating tasks in the task menu, with the real Taskwarrior and a throwaway database.

Run: python3 tests/nested.py exec python3 tests/test_task_chores_ui.py
Opens a temporary popup briefly. Personal tasks and settings are not changed.
"""

from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
TODAY = datetime.now().replace(hour=0, minute=0, second=0, microsecond=0)


def stamp(date):
    return date.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def chore(name, project, due, late, pending=1):
    """A weekly task: its open round is due in so many days, and each round before was finished so many days late"""
    parent = str(uuid.uuid4())
    common = {"description": name, "project": project, "recur": "weekly", "rtype": "periodic", "entry": stamp(TODAY - timedelta(days=99))}
    # In steps of 24 hours, as Taskwarrior counts them
    first = (TODAY + timedelta(days=due)).astimezone(timezone.utc) - timedelta(days=7 * len(late))
    rounds = [{**common, "uuid": str(uuid.uuid4()), "parent": parent, "imask": i, "due": stamp(first + timedelta(days=7 * i)),
               **({"status": "completed", "end": stamp(first + timedelta(days=7 * i + late[i], hours=2))} if i < len(late) else {"status": "pending"})}
              for i in range(len(late) + pending)]
    return [{**common, "uuid": parent, "status": "recurring", "due": stamp(first), "mask": "+" * len(late) + "-" * pending}] + rounds


def main():
    if not os.environ.get("WAYLAND_DISPLAY"):
        raise SystemExit("This UI check requires an active Wayland desktop.")
    if not shutil.which("task"):
        print("SKIP: Taskwarrior is not installed")
        return
    with tempfile.TemporaryDirectory(prefix="task-chores-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(Path(__file__).with_name("task-chores.qml"), work / "shell.qml")
        (work / "taskrc").write_text(f"data.location={work / 'tasks'}\nconfirmation=off\n")
        environment = {**os.environ, "TASKRC": str(work / "taskrc"), "TASKDATA": str(work / "tasks")}
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)

        def task(*arguments, **options):
            subprocess.run(["task", "rc.verbose=nothing", *arguments], env=environment, check=True, timeout=10, text=True, capture_output=True,
                           **({"stdin": subprocess.DEVNULL} | options if "input" not in options else options))

        chores = chore("Cellar", "home.garden", -16, [0, 1], pending=3) + chore("Bath", "home", 2, [1, 0, 2]) + chore("Report", "work", 1, [0])
        task("import", input=json.dumps(chores))
        # Taskwarrior makes the rounds of these; the menu must expect the same dates
        month_end = next(day for n in range(150, 400) if (day := TODAY - timedelta(days=n)).day == 31)
        for recur, start in (("monthly", month_end), ("2w", TODAY - timedelta(days=100)), ("weekdays", TODAY - timedelta(days=9)), ("2mo", month_end)):
            task("add", f"Check {recur}", "project:hosting", f"due:{start:%Y-%m-%d}", f"recur:{recur}")
        for arguments in (["Bill", "project:home", "due:today-3d"], ["Frost cover", "project:home.garden", "due:today+8d"], ["Photos", "project:home"],
                          ["Rack", "project:server.hosting"], ["Loose"]):
            task("add", *arguments)
        result = subprocess.run(["timeout", "25", shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=30)
        output = result.stdout + result.stderr
        assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
        assert "TypeError" not in output and "Binding loop" not in output, output
        print("PASS: projects, the timeline of repeating tasks, and finishing or pushing back several rounds at once")


if __name__ == "__main__":
    main()
