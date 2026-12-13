import datetime as dt
import http.server
import importlib.util
import json
import socketserver
import tempfile
import threading
import unittest
from pathlib import Path


SCRIPT_PATH = (
    Path(__file__).resolve().parent.parent
    / "scripts"
    / "calendar"
    / "sync_calendars.py"
)

spec = importlib.util.spec_from_file_location("sync_calendars", SCRIPT_PATH)
assert spec and spec.loader
sync_mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sync_mod)


SAMPLE_ICS_UNI = """BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Test//Calendar//EN
BEGIN:VEVENT
UID:lecture-1@uni.edu
DTSTART;TZID=Europe/Berlin:20261207T100000
DTEND;TZID=Europe/Berlin:20261207T113000
RRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=4
EXDATE;TZID=Europe/Berlin:20261214T100000
SUMMARY:Compiler Construc
 tion\\, Part 1
LOCATION:50.34 HS -101
DESCRIPTION:Bring laptop\\nSlides online
END:VEVENT
BEGIN:VEVENT
UID:lecture-1@uni.edu
RECURRENCE-ID;TZID=Europe/Berlin:20261209T100000
DTSTART;TZID=Europe/Berlin:20261209T140000
DTEND;TZID=Europe/Berlin:20261209T153000
SUMMARY:Compiler Construction (Moved)
LOCATION:50.34 Room 202
END:VEVENT
BEGIN:VEVENT
UID:holiday-1@uni.edu
DTSTART;VALUE=DATE:20261209
DTEND;VALUE=DATE:20261210
SUMMARY:Reading Day
END:VEVENT
BEGIN:VEVENT
UID:cancelled-1@uni.edu
DTSTART;TZID=Europe/Berlin:20261209T160000
DTEND;TZID=Europe/Berlin:20261209T170000
STATUS:CANCELLED
SUMMARY:Cancelled Seminar
END:VEVENT
END:VCALENDAR
"""

SAMPLE_ICS_PERSONAL = """BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Test//Personal//EN
BEGIN:VEVENT
UID:gym-1@personal
DTSTART;TZID=W. Europe Standard Time:20261209T143000
DTEND;TZID=W. Europe Standard Time:20261209T160000
SUMMARY:Aikido Practice
LOCATION:Dojo
END:VEVENT
BEGIN:VEVENT
UID:trip-1@personal
DTSTART;VALUE=DATE:20261210
DTEND;VALUE=DATE:20261212
SUMMARY:Weekend Trip
END:VEVENT
END:VCALENDAR
"""


SAMPLE_ICS_DETAILS = """BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Test//Details//EN
BEGIN:VEVENT
UID:meeting-1@work
DTSTART;TZID=Europe/Berlin:20261207T090000
DTEND;TZID=Europe/Berlin:20261207T093000
RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO;COUNT=3
SUMMARY:Standup
STATUS:TENTATIVE
URL:https://example.com/standup
X-GOOGLE-CONFERENCE:https://meet.example.com/abc
ORGANIZER;CN="Doe\\, Jane":mailto:jane@example.com
ATTENDEE;CN=Ben;ROLE=REQ-PARTICIPANT;PARTSTAT=ACCEPTED:mailto:ben@example.com
ATTENDEE;ROLE=OPT-PARTICIPANT;PARTSTAT=NEEDS-ACTION:mailto:opt@example.com
END:VEVENT
BEGIN:VEVENT
UID:meeting-1@work
RECURRENCE-ID;TZID=Europe/Berlin:20261221T090000
DTSTART;TZID=Europe/Berlin:20261221T100000
DTEND;TZID=Europe/Berlin:20261221T103000
SUMMARY:Standup (Moved)
END:VEVENT
BEGIN:VEVENT
UID:plain-1@work
DTSTART;TZID=Europe/Berlin:20261208T120000
DTEND;TZID=Europe/Berlin:20261208T130000
SUMMARY:Lunch
END:VEVENT
END:VCALENDAR
"""


class TestCalendarSync(unittest.TestCase):
    def test_normalize_url(self):
        self.assertEqual(sync_mod.normalize_url("webcal://example.com/a.ics"), "https://example.com/a.ics")
        self.assertEqual(sync_mod.normalize_url("WEBCALS://example.com/b.ics"), "https://example.com/b.ics")
        self.assertEqual(sync_mod.normalize_url("https://example.com/c.ics"), "https://example.com/c.ics")

    def test_multi_calendar_recurrence_exdate_override_allday(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            uni_ics = tmp_path / "uni.ics"
            pers_ics = tmp_path / "personal.ics"
            uni_ics.write_text(SAMPLE_ICS_UNI, encoding="utf-8")
            pers_ics.write_text(SAMPLE_ICS_PERSONAL, encoding="utf-8")

            cfg_path = tmp_path / "calendars.json"
            cfg_path.write_text(
                json.dumps(
                    {
                        "refreshMinutes": 15,
                        "reminderMinutes": 15,
                        "calendars": [
                            {"id": "uni", "name": "Uni", "url": uni_ics.as_uri(), "color": "#afd18a"},
                            {"id": "personal", "name": "Personal", "url": str(pers_ics), "color": "blue", "reminders": False},
                            {"id": "off", "name": "Disabled", "url": str(pers_ics), "enabled": False},
                        ],
                    }
                ),
                encoding="utf-8",
            )

            result = sync_mod.sync_calendars(
                config_path=cfg_path,
                cache_dir=tmp_path / "cache",
                window_start=dt.date(2026, 12, 1),
                window_end=dt.date(2026, 12, 31),
            )

            self.assertEqual(len(result["calendars"]), 3)
            self.assertFalse(result["calendars"][2]["enabled"])

            events = result["events"]
            titles = [e["title"] for e in events]
            self.assertNotIn("Cancelled Seminar", titles)

            # Check folded line + escaped comma unescaping
            dec7 = [e for e in events if e["startDate"] == "2026-12-07"]
            self.assertEqual(len(dec7), 1)
            self.assertEqual(dec7[0]["title"], "Compiler Construction, Part 1")
            self.assertEqual(dec7[0]["color"], "#afd18a")
            self.assertEqual(dec7[0]["description"], "Bring laptop\nSlides online")

            # Dec 14 excluded by EXDATE; Dec 16 should still exist
            dec14 = [e for e in events if e["startDate"] == "2026-12-14"]
            dec16 = [e for e in events if e["startDate"] == "2026-12-16"]
            self.assertEqual(len(dec14), 0)
            self.assertEqual(len(dec16), 1)

            # Dec 9 should have: all-day Reading Day, moved lecture at 14:00, Aikido at 14:30
            dec9 = [e for e in events if e["startDate"] == "2026-12-09"]
            self.assertEqual(len(dec9), 3)
            all_day = [e for e in dec9 if e["allDay"]]
            self.assertEqual(len(all_day), 1)
            self.assertEqual(all_day[0]["title"], "Reading Day")
            self.assertEqual(all_day[0]["endDate"], "2026-12-09")

            timed_dec9 = [e for e in dec9 if not e["allDay"]]
            self.assertEqual([e["title"] for e in timed_dec9], ["Compiler Construction (Moved)", "Aikido Practice"])
            self.assertEqual(timed_dec9[0]["color"], "#afd18a")
            self.assertTrue(timed_dec9[0]["reminders"])
            self.assertEqual(timed_dec9[1]["color"], "blue")
            self.assertFalse(timed_dec9[1]["reminders"])
            self.assertEqual(result["reminderMinutes"], 15)

            # Multi-day all-day event Dec 10-11 (exclusive DTEND 20261212)
            trip = [e for e in events if e["title"] == "Weekend Trip"][0]
            self.assertTrue(trip["allDay"])
            self.assertEqual(trip["startDate"], "2026-12-10")
            self.assertEqual(trip["endDate"], "2026-12-11")

    def test_describe_rrule(self):
        self.assertEqual(sync_mod.describe_rrule("FREQ=DAILY"), "Daily")
        self.assertEqual(sync_mod.describe_rrule("FREQ=WEEKLY;BYDAY=MO,WE;COUNT=4"), "Weekly on Mon, Wed, 4 times")
        self.assertEqual(sync_mod.describe_rrule("FREQ=WEEKLY;INTERVAL=2;BYDAY=FR;UNTIL=20270131T000000Z"),
                         "Every 2 weeks on Fri, until 2027-01-31")
        self.assertEqual(sync_mod.describe_rrule("FREQ=MONTHLY;BYDAY=-1FR"), "Monthly on the last Fri")
        self.assertEqual(sync_mod.describe_rrule("FREQ=MONTHLY;BYMONTHDAY=1,15"), "Monthly on day 1, 15")

    def test_event_details_with_both_parsers(self):
        cal = {"id": "work", "name": "Work", "color": "blue"}
        tz = sync_mod.ZoneInfo("Europe/Berlin")
        raw = SAMPLE_ICS_DETAILS.encode("utf-8")
        parsers = [sync_mod.expand_with_stdlib]
        if sync_mod.HAS_ICALENDAR:
            parsers.append(sync_mod.expand_with_icalendar)
        for parser in parsers:
            with self.subTest(parser=parser.__name__):
                events = parser(raw, cal, dt.date(2026, 12, 1), dt.date(2026, 12, 31), tz)
                by_date = {e["startDate"]: e for e in events}
                self.assertEqual(sorted(by_date), ["2026-12-07", "2026-12-08", "2026-12-21"])

                standup = by_date["2026-12-07"]
                self.assertEqual(standup["organizer"], {"name": "Doe, Jane", "email": "jane@example.com", "role": "", "status": ""})
                self.assertEqual(standup["attendees"], [
                    {"name": "Ben", "email": "ben@example.com", "role": "REQ-PARTICIPANT", "status": "ACCEPTED"},
                    {"name": "", "email": "opt@example.com", "role": "OPT-PARTICIPANT", "status": "NEEDS-ACTION"},
                ])
                self.assertEqual(standup["url"], "https://example.com/standup")
                self.assertEqual(standup["conferenceUrl"], "https://meet.example.com/abc")
                self.assertEqual(standup["status"], "TENTATIVE")
                self.assertEqual(standup["recurrence"], "Every 2 weeks on Mon, 3 times")

                moved = by_date["2026-12-21"]
                self.assertEqual(moved["title"], "Standup (Moved)")
                self.assertEqual(moved["recurrence"], "Every 2 weeks on Mon, 3 times")

                lunch = by_date["2026-12-08"]
                self.assertEqual((lunch["organizer"], lunch["attendees"], lunch["url"], lunch["recurrence"]), (None, [], "", ""))

    def test_http_etag_cache_and_offline_fallback(self):
        state = {"hits": 0, "fail": False}

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                state["hits"] += 1
                if state["fail"]:
                    self.send_response(503)
                    self.end_headers()
                    return
                if self.headers.get("If-None-Match") == '"v1"':
                    self.send_response(304)
                    self.end_headers()
                    return
                body = SAMPLE_ICS_PERSONAL.encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/calendar")
                self.send_header("ETag", '"v1"')
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, format, *args):
                pass

        with socketserver.TCPServer(("127.0.0.1", 0), Handler) as httpd:
            port = httpd.server_address[1]
            thread = threading.Thread(target=httpd.serve_forever, daemon=True)
            thread.start()
            try:
                with tempfile.TemporaryDirectory() as tmp:
                    tmp_path = Path(tmp)
                    cache_dir = tmp_path / "cache"
                    cfg_path = tmp_path / "calendars.json"
                    cfg_path.write_text(
                        json.dumps(
                            {
                                "refreshMinutes": 30,
                                "calendars": [
                                    {
                                        "id": "remote",
                                        "name": "Remote",
                                        "url": f"http://127.0.0.1:{port}/cal.ics",
                                        "color": "#d1b38a",
                                    }
                                ],
                            }
                        ),
                        encoding="utf-8",
                    )

                    # First fetch downloads over HTTP
                    r1 = sync_mod.sync_calendars(cfg_path, cache_dir, dt.date(2026, 12, 1), dt.date(2026, 12, 31))
                    self.assertEqual(state["hits"], 1)
                    self.assertEqual(len(r1["events"]), 2)
                    self.assertFalse(r1["calendars"][0]["fromCache"])

                    # Second fetch within refreshMinutes uses cache without hitting server
                    r2 = sync_mod.sync_calendars(cfg_path, cache_dir, dt.date(2026, 12, 1), dt.date(2026, 12, 31))
                    self.assertEqual(state["hits"], 1)
                    self.assertTrue(r2["calendars"][0]["fromCache"])

                    # Forced refresh when server is down still serves cached events + surfaces error
                    state["fail"] = True
                    r3 = sync_mod.sync_calendars(
                        cfg_path, cache_dir, dt.date(2026, 12, 1), dt.date(2026, 12, 31), force=True
                    )
                    self.assertEqual(state["hits"], 2)
                    self.assertEqual(len(r3["events"]), 2)
                    self.assertIn("503", r3["calendars"][0]["error"])
            finally:
                httpd.shutdown()


if __name__ == "__main__":
    unittest.main()
