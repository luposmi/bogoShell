#!/usr/bin/env python3
"""Run the calendar inspect mode (S, hjkl, details popup) on an active Wayland desktop.

Run: python3 tests/test_calendar_inspect_ui.py [screenshot-dir]
Opens a temporary window briefly. Uses a fixture calendar and fake tasks in temporary
XDG directories; personal calendars, tasks and settings are not read or changed.
"""

import datetime as dt
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from test_taskwarrior import FIXTURE, ROOT


def ics(monday: dt.date) -> str:
    def stamp(day_offset: int, hour: int, minute: int = 0) -> str:
        return (dt.datetime.combine(monday + dt.timedelta(days=day_offset), dt.time(hour, minute))).strftime("%Y%m%dT%H%M%S")

    def day(offset: int) -> str:
        return (monday + dt.timedelta(days=offset)).strftime("%Y%m%d")

    return "\n".join([
        "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Test//Inspect//EN",
        "BEGIN:VEVENT", "UID:holiday@fixture", f"DTSTART;VALUE=DATE:{day(0)}", f"DTEND;VALUE=DATE:{day(1)}",
        "SUMMARY:Holiday", "END:VEVENT",
        "BEGIN:VEVENT", "UID:standup@fixture", f"DTSTART:{stamp(0, 9)}", f"DTEND:{stamp(0, 9, 30)}",
        "RRULE:FREQ=WEEKLY;COUNT=2", "SUMMARY:Standup", "LOCATION:Room 1",
        "URL:https://example.com/standup", "X-GOOGLE-CONFERENCE:https://meet.example.com/abc",
        "ORGANIZER;CN=Jane Doe:mailto:jane@example.com",
        "ATTENDEE;CN=Ben;PARTSTAT=ACCEPTED;ROLE=REQ-PARTICIPANT:mailto:ben@example.com",
        "ATTENDEE;PARTSTAT=NEEDS-ACTION;ROLE=OPT-PARTICIPANT:mailto:opt@example.com",
        "DESCRIPTION:Agenda at https://example.com/agenda\\nBring notes", "END:VEVENT",
        "BEGIN:VEVENT", "UID:review@fixture", f"DTSTART:{stamp(0, 14)}", f"DTEND:{stamp(0, 15)}",
        "SUMMARY:Review", "END:VEVENT",
        "BEGIN:VEVENT", "UID:lunch@fixture", f"DTSTART:{stamp(1, 13, 30)}", f"DTEND:{stamp(1, 14, 30)}",
        "SUMMARY:Lunch talk", "END:VEVENT",
        "BEGIN:VEVENT", "UID:retro@fixture", f"DTSTART:{stamp(4, 10)}", f"DTEND:{stamp(4, 11)}",
        "SUMMARY:Retro", "END:VEVENT",
        "END:VCALENDAR", "",
    ])


def main():
    if not os.environ.get("WAYLAND_DISPLAY"):
        raise SystemExit("This UI check requires an active Wayland desktop.")
    today = dt.date.today()
    monday = today + dt.timedelta(days=7 - today.weekday())  # next week, never today
    with tempfile.TemporaryDirectory(prefix="calendar-inspect-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(Path(__file__).with_name("calendar-inspect.qml"), work / "shell.qml")
        (work / "bin").mkdir()
        fake_task = work / "bin/task"
        fake_task.write_text(FIXTURE)
        fake_task.chmod(0o755)
        due = dt.datetime.combine(monday, dt.time(12)).astimezone(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        (work / "state.json").write_text(json.dumps({"tasks": [{
            "uuid": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "id": 1, "description": "Pay rent",
            "status": "pending", "due": due, "project": "home", "urgency": 8.5}]}))

        environment = {**os.environ, "TEST_TASK_DIR": str(work), "TEST_MONDAY": monday.isoformat(),
                       "PATH": str(work / "bin") + os.pathsep + os.environ["PATH"]}
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        calendar_file = work / "fixture.ics"
        calendar_file.write_text(ics(monday))
        (work / "config/illogical-impulse").mkdir()
        (work / "config/illogical-impulse/calendars.json").write_text(json.dumps(
            {"calendars": [{"id": "fixture", "name": "Fixture", "url": str(calendar_file), "color": "blue"}]}))
        screenshots = Path(sys.argv[1]) if len(sys.argv) > 1 else work / "shots"
        screenshots.mkdir(parents=True, exist_ok=True)
        environment["TEST_OUT_DIR"] = str(screenshots)

        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=60)
        output = result.stdout + result.stderr
        assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
        assert "go to day" in output, "the go-to-day phase did not run"
        print("PASS: calendar inspect navigation, details data, popup placement and go to day")


if __name__ == "__main__":
    main()
