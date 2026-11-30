#!/usr/bin/env python3
"""Exercise the real QML service headlessly, with no access to personal tasks.

Run: python3 tests/test_taskwarrior.py
Requires Quickshell and Qt's offscreen platform plugin.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SERVICE = ROOT / "dots/.config/quickshell/ii/services/Taskwarrior.qml"
FIXTURE = r'''#!/usr/bin/python3
import json, os, pathlib, sys, time
root = pathlib.Path(os.environ["TEST_TASK_DIR"])
args = sys.argv[1:]
try:
    lock = os.open(root / "lock", os.O_CREAT | os.O_EXCL | os.O_WRONLY)
except FileExistsError:
    (root / "collision").touch()
    sys.exit(99)
try:
    with (root / "commands.jsonl").open("a") as log:
        log.write(json.dumps(args) + "\n")
    time.sleep(0.04)
    state = json.loads((root / "state.json").read_text())
    if args[-1] == "export":
        if state.get("malformed_next"):
            state.pop("malformed_next")
            print("invalid JSON")
        else:
            print(json.dumps([t for t in state["tasks"] if t.get("status") != "completed"]))
        if state.get("synced"):
            state.pop("synced")
            state["malformed_next"] = True
    elif args[-1] == "_projects":
        if "rc.list.all.projects=yes" in args:
            projects = sorted({t["project"] for t in state["tasks"] if t.get("project")} | set(state.get("extra_projects", [])))
        else:
            projects = sorted({t["project"] for t in state["tasks"] if t.get("project") and t.get("status") != "completed"})
        print("\n".join(projects))
    elif "add" in args:
        idx = args.index("add")
        rest = args[idx + 1:]
        sep = rest.index("--") if "--" in rest else len(rest)
        mods = rest[:sep]
        desc = " ".join(rest[sep + 1:])
        task = {"uuid": f"eeeeeeee-eeee-eeee-eeee-{len(state['tasks']) + 1:012d}",
                "id": len(state["tasks"]) + 1, "description": desc, "status": "pending", "urgency": 10.0}
        for m in mods:
            if m.startswith("priority:"):
                task["priority"] = m.split(":", 1)[1]
            elif m.startswith("project:"):
                task["project"] = m.split(":", 1)[1]
            elif m.startswith("due:"):
                import datetime
                raw_due = m.split(":", 1)[1]
                local_tz = datetime.datetime.now().astimezone().tzinfo
                if raw_due == "eod":
                    dt_local = datetime.datetime.now(local_tz).replace(hour=23, minute=59, second=59, microsecond=0)
                else:
                    dt_local = datetime.datetime.fromisoformat(raw_due).replace(tzinfo=local_tz)
                task["due"] = dt_local.astimezone(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        state["tasks"].append(task)
    elif args[-1] == "sync":
        state["tasks"].append({"uuid": "remote", "description": "Remote task", "urgency": 1})
        state["synced"] = True
    else:
        uuid, action = args[-2:]
        if uuid.startswith("dddd"):
            print("fixture mutation failed", file=sys.stderr)
            sys.exit(1)
        task = next(t for t in state["tasks"] if t["uuid"] == uuid)
        if action == "done":
            task["status"] = "completed"
        elif action == "start":
            task["start"] = "20261129T100000Z"
        elif action == "stop":
            task.pop("start", None)
    (root / "state.json").write_text(json.dumps(state))
finally:
    os.close(lock)
    (root / "lock").unlink()
'''


def run_case(missing=False, timezone="Europe/Berlin"):
    with tempfile.TemporaryDirectory(prefix="taskwarrior-qml-") as temporary:
        work = Path(temporary)
        (work / "services").mkdir()
        shutil.copy(SERVICE, work / "services/Taskwarrior.qml")
        shutil.copy(Path(__file__).with_name("taskwarrior-service.qml"), work / "shell.qml")
        (work / "bin").mkdir()
        (work / "runtime").mkdir(mode=0o700)
        fake_task = work / "bin/task"
        if not missing:
            fake_task.write_text(FIXTURE)
            fake_task.chmod(0o755)
        tasks = [
            {"uuid": f"{letter * 8}-{letter * 4}-{letter * 4}-{letter * 4}-{letter * 12}",
             "description": letter, "urgency": 1,
             **({"start": "20261128T100000Z"} if letter == "c" else {})}
            for letter in "abcd"
        ]
        (work / "state.json").write_text(json.dumps({"tasks": tasks}))
        environment = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "XDG_RUNTIME_DIR": str(work / "runtime"),
            "PATH": str(work / "bin"),
            "TZ": timezone,
            "TEST_TASK_DIR": str(work),
            "TEST_MISSING_TASK": "1" if missing else "0",
        }
        environment.pop("WAYLAND_DISPLAY", None)
        result = subprocess.run(
            [shutil.which("qs"), "-p", str(work), "--no-color"],
            env=environment, capture_output=True, text=True, timeout=20,
        )
        output = result.stdout + result.stderr
        assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
        if not missing:
            assert not (work / "collision").exists(), "Task commands overlapped"
            commands = [json.loads(line) for line in (work / "commands.jsonl").read_text().splitlines()]
            actions = [command[-1] for command in commands]
            assert actions.count("sync") == 1, commands
            assert actions.count("start") == 2, commands
            assert actions.count("done") == actions.count("stop") == 1, commands
            for index, action in enumerate(actions):
                if action in ("done", "start", "stop", "sync"):
                    assert actions[index + 1] == "export", commands
            assert all(command[:2] == ["rc.confirmation=off", "rc.verbose=nothing"]
                       for command in commands if command[-1] in ("done", "start", "stop")), commands
        print(f"PASS: {'missing executable' if missing else 'service integration'} ({timezone})")


def run_real_cli():
    executable = shutil.which("task")
    if not executable:
        print("SKIP: real Taskwarrior CLI (task not installed)")
        return
    with tempfile.TemporaryDirectory(prefix="taskwarrior-cli-") as temporary:
        work = Path(temporary)
        taskrc = work / "taskrc"
        taskrc.write_text(f"data.location={work / 'data'}\nconfirmation=off\n")
        environment = {**os.environ, "TASKRC": str(taskrc), "TASKDATA": str(work / "data")}

        def task(*arguments):
            return subprocess.run([executable, *arguments], env=environment, check=True,
                                  capture_output=True, text=True, timeout=10).stdout

        task("rc.verbose=nothing", "add", "Popup integration test", "due:tomorrow")
        exported = json.loads(task("rc.verbose=nothing", "status:pending", "export"))
        assert len(exported) == 1 and exported[0]["due"].endswith("Z"), exported
        uuid = exported[0]["uuid"]
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "start")
        assert json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]["start"]
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "stop")
        assert "start" not in json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "done")
        assert json.loads(task("rc.verbose=nothing", "status:pending", "export")) == []
        print("PASS: real Taskwarrior CLI with isolated SQLite data")


if __name__ == "__main__":
    run_case()
    run_case(timezone="America/Los_Angeles")
    run_case(missing=True)
    run_real_cli()
