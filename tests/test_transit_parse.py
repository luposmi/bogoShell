#!/usr/bin/env python3
"""Unit tests for the departures widget's EFA parsing (modules/ii/overlay/transit/transit.js).

Run: python3 tests/test_transit_parse.py (needs node)
The fixtures are trimmed answers of the KVV journey planner (tests/fixtures/efa).
"""

import json
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
LIBRARY = ROOT / "modules" / "ii" / "overlay" / "transit" / "transit.js"
FIXTURES = Path(__file__).resolve().parent / "fixtures" / "efa"

HARNESS = r"""
const vm = require("vm");
const source = require("fs").readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "");
const context = { result: null, input: JSON.parse(require("fs").readFileSync(0, "utf8")) };
vm.runInNewContext(source + "\nresult = (function (T) {" + context.input.code + "})({ stopsUrl, departuresUrl, tripsUrl, "
    + "boarding, boardings, sameDeparture, updatePin, minutesLeft, departureTime, parseStops, parseDepartures, parseTrips, lineColor, until, clock, reachable, notices, stripHtml, lineName });", context);
console.log(JSON.stringify(context.result));
"""


def run(code, **data):
    node = shutil.which("node")
    if not node:
        raise unittest.SkipTest("node is not installed")
    result = subprocess.run([node, "-e", HARNESS, str(LIBRARY)], capture_output=True, text=True, check=True,
                            input=json.dumps({"code": code, **data}))
    return json.loads(result.stdout)


def fixture(name):
    return json.loads((FIXTURES / f"{name}.json").read_text())


class TransitParseTest(unittest.TestCase):
    def test_urls(self):
        out = run('return [T.stopsUrl("https://x/efa", "Durlach Bf"), T.departuresUrl("https://x/efa", "de:08212:90"), '
                  'T.tripsUrl("https://x/efa", "de:1", "de:2", 3)];')
        self.assertIn("XSLT_STOPFINDER_REQUEST?outputFormat=rapidJSON&type_sf=any&name_sf=Durlach%20Bf", out[0])
        self.assertIn("name_dm=de%3A08212%3A90", out[1])
        self.assertIn("useRealtime=1", out[1])
        self.assertIn("name_origin=de%3A1&type_destination=any&name_destination=de%3A2", out[2])
        self.assertIn("calcNumberOfTrips=3", out[2])

    def test_stops(self):
        stops = run("return T.parseStops(input.data);", data=fixture("stops"))
        self.assertTrue(all(stop["id"].startswith("de:") for stop in stops), stops)
        self.assertTrue(any(stop["name"] == "Durlach, Bahnhof" for stop in stops), stops)
        qualities = [location["matchQuality"] for location in sorted(fixture("stops")["locations"], key=lambda l: -l.get("matchQuality", 0))
                     if location["type"] == "stop"]
        self.assertEqual(qualities, sorted(qualities, reverse=True))

    def test_departures(self):
        data = fixture("departures")
        departures = run("return T.parseDepartures(input.data);", data=data)
        self.assertEqual(len(departures), len(data["stopEvents"]))
        first = departures[0]
        event = data["stopEvents"][0]
        self.assertEqual(first["line"], event["transportation"]["number"].replace(" ", ""))
        self.assertEqual(first["destination"], event["transportation"]["destination"]["name"])
        self.assertTrue(first["platform"])
        self.assertFalse(any(d["platform"].startswith(("Gleis", "Bstg")) for d in departures), "platform words are dropped")
        self.assertIsInstance(first["planned"], int)
        expected_delay = round((run(f'return Date.parse("{event["departureTimeEstimated"]}") - Date.parse("{event["departureTimePlanned"]}");') / 60000))
        self.assertEqual(first["delay"], expected_delay)
        self.assertIn(first["mode"], ("tram", "sbahn", "train", "bus"))
        self.assertTrue(any(d["notices"] for d in departures), "the construction notice is read")
        notice = next(d["notices"][0] for d in departures if d["notices"])
        self.assertNotIn("<", notice["text"])
        self.assertTrue(notice["title"])

    def test_cancelled_and_platform_change(self):
        data = fixture("departures")
        event = data["stopEvents"][0]
        event["realtimeStatus"] = ["MONITORED", "TRIP_CANCELLED"]
        event["location"]["properties"]["plannedPlatformName"] = "99"
        first = run("return T.parseDepartures(input.data)[0];", data=data)
        self.assertTrue(first["cancelled"])
        self.assertTrue(first["platformChanged"])

    def test_trips(self):
        data = fixture("trips")
        trips = run("return T.parseTrips(input.data);", data=data)
        self.assertEqual(len(trips), len(data["journeys"]))
        trip = trips[0]
        self.assertEqual([leg["line"] for leg in trip["lines"]], [l["transportation"]["number"].replace(" ", "")
                                                                  for l in data["journeys"][0]["legs"] if l.get("transportation")])
        self.assertEqual(trip["platform"], data["journeys"][0]["legs"][0]["origin"]["properties"]["platformName"])
        self.assertGreater(trip["arrival"], trip["departure"])
        self.assertEqual(trip["legs"][0]["to"], "Karlsruhe-Durlach")

    def test_walking_legs(self):
        data = fixture("trips")
        journey = data["journeys"][0]
        ride = journey["legs"][0]
        walk = json.loads(json.dumps(ride))
        walk.pop("transportation")
        walk["duration"] = 180
        journey["legs"] = [walk, ride]
        trip = run("return T.parseTrips(input.data)[0];", data=data)
        self.assertTrue(trip["legs"][0]["walk"])
        self.assertEqual(len(trip["lines"]), 1, "walking is not a line")
        self.assertEqual(trip["legs"][0]["duration"], 3)

    def test_boarding_identity(self):
        actual = run("""const e = T.parseDepartures(input.events)[0];
            const trip = T.parseTrips(input.trips)[0];
            const source = {key: "route:a>b", id: "a"};
            const first = T.boarding(trip, source);
            return [e.stopId, e.tripCode, first.stopId, first.realtimeId, first.avmsId, first.destination,
                T.boarding({legs: [{walk:true}]}, source),
                T.boardings([trip, {legs: [{walk:true}, trip.legs[0]]}], source).length];""",
                     events=fixture("departures"), trips=fixture("trips"))
        self.assertEqual(actual, ["de:08212:90", 90, "de:08212:90", "de:rlp:s3::38344|1556",
                                  "38344-801539-8000191-155600", "Germersheim, Bahnhof", None, 1])

    def test_pin_matching(self):
        out = run("""const base = {stopId:"A", line:"S2", destination:"Spöck", planned:300000};
            const matches = (a,b) => T.sameDeparture({...base,...a}, {...base,...b});
            return [matches({}, {line:" s2 ", destination:"SPÖCK", platform:"3", estimated:480000}),
                matches({}, {planned:360000}), matches({}, {stopId:"B"}), matches({}, {line:"2"}),
                matches({}, {destination:"Ettlingen"}), matches({directionId:"1"}, {directionId:"2"}),
                matches({tripCode:0},{tripCode:1}), matches({tripCode:12},{tripCode:"12",line:"S3"}),
                matches({avmsId:"a"}, {avmsId:"b"}), matches({realtimeId:"a"}, {realtimeId:"b"}),
                matches({realtimeId:"a"}, {realtimeId:"a",destination:"Short turn"}),
                matches({avmsId:"a"}, {avmsId:"a",planned:86700000}),
                matches({realtimeId:"x",avmsId:"a"}, {realtimeId:"x",avmsId:"b"})];""")
        self.assertEqual(out, [True] + [False] * 9 + [True, False, False])

    def test_prefer_strong_match_to_identical_timetable(self):
        actual = run("""const e = {stopId:"A", line:"4", destination:"Waldstadt", planned:300000};
            const pin = {...e, realtimeId:"mine", source:{key:"station:A"}, watchKey:"station:A"};
            const result = T.updatePin(pin,[{...e,delay:0,estimated:e.planned},
                {...e,realtimeId:"mine",estimated:540000,delay:4}]);
            return [result.stale,result.delay];""")
        self.assertEqual(actual, [False, 4])

    def test_refresh_and_station_fallback(self):
        out = run("""const source = {key:"route:b>a",cardKey:"route:a>b",id:"b"};
            const e = {stopId:"S",line:"S2",destination:"Spöck",planned:480000,estimated:480000,delay:0,platform:"1"};
            const pin = {...e,source,watchKey:source.key};
            const late = T.updatePin(pin,[{...e,estimated:660000,delay:3,platform:"2",platformChanged:true}]);
            const missing = T.updatePin(late,[{...e,planned:600000}]);
            const failed = T.updatePin(missing,null);
            const ambiguous = T.updatePin(failed,[{...e,tripCode:1},{...e,tripCode:2}]);
            const noEstimate = T.updatePin(failed,[{...e,estimated:null,delay:null}]);
            const recovered = T.updatePin(failed,[{...e,estimated:720000,delay:4,realtimeId:"train"}]);
            const cancelled = T.updatePin(recovered,[{...e,cancelled:true}]);
            return [late.platform,late.platformChanged,late.delay,T.minutesLeft(late,0),missing.watchKey,
                failed.stale,ambiguous.stale,T.departureTime(ambiguous),noEstimate.stale,T.departureTime(noEstimate),
                recovered.stale,recovered.delay,recovered.source.key,recovered.realtimeId,cancelled.cancelled,
                T.minutesLeft(recovered,670000),T.minutesLeft(recovered,740000)];""")
        self.assertEqual(out, ["2", True, 3, 11, "station:S", True, True, 660000, True, 660000,
                               False, 4, "route:b>a", "train", True, 0, 0])

    def test_colors_and_times(self):
        out = run("""const now = Date.parse("2026-12-15T14:00:00Z");
            return { s1: T.lineColor("S1", "sbahn"), s7: T.lineColor("S7", "sbahn"), tram4: T.lineColor("4", "tram"),
                     bus: T.lineColor("62", "bus"), re: T.lineName({ number: "RE 1" }),
                     soon: T.until(now + 4 * 60000 + 5000, now), now: T.until(now - 1000, now),
                     later: T.until(now + 90 * 60000, now) === T.clock(now + 90 * 60000),
                     reachable: T.reachable([{ departure: now + 3 * 60000 }, { departure: now + 10 * 60000 }], now, 5).length };""")
        self.assertEqual(out["s1"], {"background": "#00A76D", "text": "#FFFFFF"})
        self.assertEqual(out["s7"]["text"], "#141414", "dark text on yellow")
        self.assertEqual(out["tram4"]["background"], "#F4C204")
        self.assertEqual(out["bus"]["background"], "#7A2E8E")
        self.assertEqual(out["re"], "RE1")
        self.assertEqual((out["soon"], out["now"]), ("4 min", "now"))
        self.assertTrue(out["later"])
        self.assertEqual(out["reachable"], 1, "5 minutes to walk: the train in 3 minutes is gone")


if __name__ == "__main__":
    unittest.main()
