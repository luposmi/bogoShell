#!/usr/bin/env python3
"""A stand-in for the KVV journey planner (EFA rapidJSON) for tests (standard library only).

Usage: fake_efa.py PORT LOG_FILE
Answers XSLT_STOPFINDER_REQUEST, XSLT_DM_REQUEST and XSLT_TRIP_REQUEST2 with the recorded answers in
fixtures/efa, their times moved so the first one is two minutes from now. Each request's query is
appended to LOG_FILE as a JSON line.
"""

from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import sys
from urllib.parse import parse_qs, urlparse

FIXTURES = Path(__file__).resolve().parent / "fixtures" / "efa"
TIME = re.compile(r'"(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ)"')
# Departure and arrival times only (not when a notice was written)
TRIP_TIME = re.compile(r'"(?:departure|arrival)Time\w*": "(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ)"')
HAUPTBAHNHOF = {"id": "de:08212:90", "isGlobalId": True, "name": "Karlsruhe, Hauptbahnhof", "disassembledName": "Hauptbahnhof",
                "type": "stop", "matchQuality": 1000, "parent": {"name": "Karlsruhe", "type": "locality"}}


def shifted(name):
    text = (FIXTURES / f"{name}.json").read_text()
    times = [datetime.strptime(match, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc) for match in TRIP_TIME.findall(text)]
    if not times:
        return text
    offset = datetime.now(timezone.utc) + timedelta(minutes=2) - min(times)
    offset = timedelta(minutes=round(offset.total_seconds() / 60))

    def move(match):
        moved = datetime.strptime(match.group(1), "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc) + offset
        return match.group(0).replace(match.group(1), moved.strftime("%Y-%m-%dT%H:%M:%SZ"))
    return TRIP_TIME.sub(move, text)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        query = {key: values[0] for key, values in parse_qs(url.query).items()}
        with open(sys.argv[2], "a") as log:
            log.write(json.dumps({"path": url.path, **query}) + "\n")
        name = {"XSLT_STOPFINDER_REQUEST": "stops", "XSLT_DM_REQUEST": "departures", "XSLT_TRIP_REQUEST2": "trips"}.get(url.path.rsplit("/", 1)[-1])
        if not name:
            self.send_error(404)
            return
        text = shifted(name)
        if name == "stops" and "hauptbahnhof" in query.get("name_sf", "").lower():  # The recording is of "Durlach Bahnhof"
            data = json.loads(text)
            data["locations"] = [HAUPTBAHNHOF]
            text = json.dumps(data)
        body = text.encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
