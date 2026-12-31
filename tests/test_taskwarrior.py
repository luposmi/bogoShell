#!/usr/bin/env python3
"""Exercise the real QML service headlessly, with no access to personal tasks.

Run: python3 tests/test_taskwarrior.py
Requires Quickshell and Qt's offscreen platform plugin.
"""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SERVICE = ROOT / "services/Taskwarrior.qml"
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
        if "status:completed" in args:
            print(json.dumps([t for t in state["tasks"] if t.get("status") == "completed"]))
        else:
            if state.get("malformed_next"):
                state.pop("malformed_next")
                print("invalid JSON")
            else:
                print(json.dumps([t for t in state["tasks"] if t.get("status") not in ("completed", "deleted")]))
            if state.get("synced"):
                state.pop("synced")
                state["malformed_next"] = True
    elif "calc" in args:
        import datetime, re
        raw = args[-1]
        now = datetime.datetime.now().replace(microsecond=0)
        midnight = now.replace(hour=0, minute=0, second=0)
        base = {"now": now, "today": midnight, "eod": midnight + datetime.timedelta(days=1, seconds=-1)}
        rel = re.fullmatch(r"(now|today|eod)\+([1-9][0-9]*)([hdwmy])", raw)
        if rel:
            n = int(rel.group(2))
            unit = rel.group(3)
            print((base[rel.group(1)] + datetime.timedelta(days=n * {"h": 0, "d": 1, "w": 7, "m": 30, "y": 365}[unit],
                                                           hours=n if unit == "h" else 0)).isoformat())
        elif raw == "tomorrow":
            print((midnight + datetime.timedelta(days=1)).isoformat())
        elif re.fullmatch(r"\d{4}-\d\d-\d\d", raw):
            print(datetime.datetime.fromisoformat(raw).isoformat())
        else:
            print(raw)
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
            if m.startswith("+"):
                task.setdefault("tags", []).append(m[1:])
            elif m.startswith("priority:"):
                task["priority"] = m.split(":", 1)[1]
            elif m.startswith("project:"):
                task["project"] = m.split(":", 1)[1]
            elif m.startswith("due:"):
                import datetime, re
                raw_due = m.split(":", 1)[1]
                task["due_raw"] = raw_due
                local_tz = datetime.datetime.now().astimezone().tzinfo
                now_local = datetime.datetime.now(local_tz)
                dur = re.fullmatch(r"([1-9][0-9]*)([hdwmy])", raw_due)
                if raw_due == "eod":
                    dt_local = now_local.replace(hour=23, minute=59, second=59, microsecond=0)
                elif dur:
                    n = int(dur.group(1))
                    unit = dur.group(2)
                    days = n * {"h": 0, "d": 1, "w": 7, "m": 30, "y": 365}[unit]
                    hours = n if unit == "h" else 0
                    dt_local = now_local + datetime.timedelta(days=days, hours=hours)
                else:
                    try:
                        dt_local = datetime.datetime.fromisoformat(raw_due).replace(tzinfo=local_tz)
                    except ValueError:
                        dt_local = now_local + datetime.timedelta(days=1)
                task["due"] = dt_local.astimezone(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
            elif ":" in m:
                k, v = m.split(":", 1)
                task[k] = v
        state["tasks"].append(task)
        if "rc.verbose=new-uuid" in args:
            print(f"Created task {task['uuid']}.")
    elif args[-1] == "sync":
        state["tasks"].append({"uuid": "remote", "description": "Remote task", "urgency": 1})
        state["synced"] = True
    elif "modify" in args:
        import datetime, re
        idx = args.index("modify")
        uuid = args[idx - 1]
        mods = args[idx + 1:]
        task = next(t for t in state["tasks"] if t["uuid"] == uuid)
        local_tz = datetime.datetime.now().astimezone().tzinfo
        now_local = datetime.datetime.now(local_tz)
        for m in mods:
            if m.startswith("due:"):
                raw_due = m.split(":", 1)[1]
                if not raw_due:
                    task.pop("due", None)
                    task.pop("due_raw", None)
                elif re.fullmatch(r"\d{8}T\d{6}Z", raw_due):
                    task["due"] = raw_due
                    task["due_raw"] = raw_due
                else:
                    task["due_raw"] = raw_due
                    rel = re.fullmatch(r"(?:(due|eod)\+)?([1-9][0-9]*)([hdwmy])", raw_due)
                    if rel:
                        base_kind, n_str, unit = rel.group(1), rel.group(2), rel.group(3)
                        n = int(n_str)
                        days = n * {"h": 0, "d": 1, "w": 7, "m": 30, "y": 365}[unit]
                        hours = n if unit == "h" else 0
                        if base_kind == "due" and task.get("due"):
                            base_dt = datetime.datetime.strptime(task["due"], "%Y%m%dT%H%M%SZ").replace(tzinfo=datetime.timezone.utc).astimezone(local_tz)
                        elif base_kind == "eod":
                            base_dt = now_local.replace(hour=23, minute=59, second=59, microsecond=0)
                        else:
                            base_dt = now_local
                        dt_local = base_dt + datetime.timedelta(days=days, hours=hours)
                    else:
                        dt_local = now_local + datetime.timedelta(days=1)
                    task["due"] = dt_local.astimezone(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
            elif m.startswith("status:"):
                task["status"] = m.split(":", 1)[1]
                if task["status"] == "pending":
                    task.pop("end", None)
            elif m.startswith("start:"):
                val = m.split(":", 1)[1]
                if val:
                    task["start"] = val
                else:
                    task.pop("start", None)
    else:
        uuid, action = args[-2:]
        if uuid.startswith("dddd"):
            print("fixture mutation failed", file=sys.stderr)
            sys.exit(1)
        task = next(t for t in state["tasks"] if t["uuid"] == uuid)
        if action == "done":
            import datetime
            task["status"] = "completed"
            task["end"] = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
            task.pop("start", None)
        elif action == "delete":
            task["status"] = "deleted"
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
            assert all(command[:3] == ["rc.confirmation=off", "rc.recurrence.confirmation=no", "rc.verbose=nothing"]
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

        created = task("rc.verbose=new-uuid", "add", "Popup integration test", "due:tomorrow")
        exported = json.loads(task("rc.verbose=nothing", "status:pending", "export"))
        assert len(exported) == 1 and exported[0]["due"].endswith("Z"), exported
        uuid = exported[0]["uuid"]
        assert uuid in created, created
        orig_due = exported[0]["due"]
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "modify", "due:due+3d")
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "modify", f"due:{orig_due}")
        assert json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]["due"] == orig_due
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "modify", "due:")
        assert "due" not in json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "start")
        orig_start = json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]["start"]
        assert orig_start
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "stop")
        assert "start" not in json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "modify", f"start:{orig_start}")
        assert json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]["start"] == orig_start
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "done")
        assert json.loads(task("rc.verbose=nothing", "status:pending", "export")) == []
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "modify", "status:pending", f"start:{orig_start}")
        restored = json.loads(task("rc.verbose=nothing", "status:pending", "export"))
        assert len(restored) == 1 and restored[0]["start"] == orig_start, restored
        task("rc.confirmation=off", "rc.verbose=nothing", uuid, "delete")
        assert json.loads(task("rc.verbose=nothing", "status:pending", "export")) == []
        # Pushing back one instance of a recurring task must not wait for the
        # "modify all pending recurrences?" question (stdin stays open, as in the shell).
        task("add", "Recurring push back", "due:tomorrow", "recur:weekly")
        task("rc.verbose=nothing", "list")
        child = json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]
        pushed = subprocess.run([executable, "rc.confirmation=off", "rc.recurrence.confirmation=no", "rc.verbose=nothing",
                                 child["uuid"], "modify", "due:due+2w"], env=environment, check=True,
                                capture_output=True, text=True, timeout=10, stdin=subprocess.PIPE)
        assert "recurrence" not in pushed.stdout, pushed.stdout
        assert json.loads(task("rc.verbose=nothing", "status:pending", "export"))[0]["due"] != child["due"]
        # A changed repeat is a copy: the old task and series are deleted, and can come back
        parent = child["parent"]
        task("rc.confirmation=off", child["uuid"], "duplicate", "recur:2w")
        for old in (child["uuid"], parent):
            task("rc.confirmation=off", "rc.recurrence.confirmation=no", old, "delete")
        both = json.loads(task("rc.verbose=nothing", "(", "status:pending", "or", "status:recurring", ")", "export"))
        assert sorted(entry["status"] for entry in both) == ["pending", "recurring"], both
        assert all(entry["recur"] == "2w" and entry["uuid"] not in (child["uuid"], parent) for entry in both), both
        for new in both:
            task("rc.confirmation=off", "rc.recurrence.confirmation=no", new["uuid"], "delete")
        task("rc.confirmation=off", "rc.recurrence.confirmation=no", parent, "modify", "status:recurring")
        task("rc.confirmation=off", "rc.recurrence.confirmation=no", child["uuid"], "modify", "status:pending")
        back = json.loads(task("rc.verbose=nothing", "(", "status:pending", "or", "status:recurring", ")", "export"))
        assert {(entry["uuid"], entry["recur"]) for entry in back} == {(child["uuid"], "weekly"), (parent, "weekly")}, back
        assert re.fullmatch(r"\d{4}-\d\d-\d\dT23:59:59\n", task("rc.verbose=nothing", "calc", "eod+2w"))
        assert task("rc.verbose=nothing", "calc", "nonsense") == "nonsense\n"
        print("PASS: real Taskwarrior CLI with isolated SQLite data")


if __name__ == "__main__":
    run_case()
    run_case(timezone="America/Los_Angeles")
    run_case(missing=True)
    run_real_cli()
