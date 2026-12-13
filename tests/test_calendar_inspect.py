#!/usr/bin/env python3
"""Check the calendar inspect-mode navigation helpers headlessly with Node.

Run: python3 tests/test_calendar_inspect.py
"""

import json
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parent.parent
LIBRARY = ROOT / "modules" / "common" / "widgets" / "calendar_inspect.js"

HARNESS = r"""
const vm = require("vm");
const source = require("fs").readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "");
const lib = {};
vm.runInNewContext(source + "\nObject.assign(lib, { dayItems, indexOfKey, closestKey, initialKey, moveVertical, resolveKey, formatDuration, timeState, linkify });", { lib });

const ev = (id, start, end, column = 0) => ({ id, displayStartMin: start, displayEndMin: end, column });
const events = {
    allDay: [{ id: "holiday" }],
    timed: [ev("late", 14 * 60, 15 * 60), ev("early", 9 * 60, 10 * 60), ev("overlapB", 9 * 60, 11 * 60, 1)],
};
const items = lib.dayItems(events, [{ uuid: "t1" }]);
const keys = list => list.map(item => item.key);
const result = {
    order: keys(items),
    downFromTop: lib.moveVertical(items, "event:holiday", 1),
    stopAtBottom: lib.moveVertical(items, "event:late", 1),
    stopAtTop: lib.moveVertical(items, "event:holiday", -1),
    missingKeyDown: lib.moveVertical(items, "event:gone", 1),
    emptyDay: lib.moveVertical([], "", 1),
    runningNow: lib.initialKey(items, 9 * 60 + 30),
    nextUpcoming: lib.initialKey(items, 12 * 60),
    afterLast: lib.initialKey(items, 20 * 60),
    otherDay: lib.initialKey(items, -1),
    closestToNoon: lib.closestKey(items, 12 * 60),
    closestToTop: lib.closestKey(items, -100),
    tieGoesEarlier: lib.closestKey(items, 9 * 60),
    keepExisting: lib.resolveKey(items, "event:late", 0),
    replaceMissing: lib.resolveKey(items, "event:gone", 13 * 60),
    resolveEmpty: lib.resolveKey([], "event:late", 0),
    durations: [lib.formatDuration(0), lib.formatDuration(90 * 60000), lib.formatDuration((26 * 60 + 5) * 60000)],
    states: [lib.timeState(100, 200, 50), lib.timeState(100, 200, 150), lib.timeState(100, 200, 260)],
    linkified: lib.linkify("See <https://a.example/x?y=1&z=2>.\nThen https://b.example/p."),
};
process.stdout.write(JSON.stringify(result));
"""


@unittest.skipUnless(shutil.which("node"), "node is required for this test")
class TestCalendarInspect(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        output = subprocess.run(["node", "-e", HARNESS, str(LIBRARY)], check=True, capture_output=True, text=True).stdout
        cls.r = json.loads(output)

    def test_day_order(self):
        # All-day first, then due tasks, then timed events by start and overlap column
        self.assertEqual(self.r["order"], ["event:holiday", "task:t1", "event:early", "event:overlapB", "event:late"])

    def test_vertical_moves_stop_at_the_ends(self):
        self.assertEqual(self.r["downFromTop"], "task:t1")
        self.assertEqual(self.r["stopAtBottom"], "event:late")
        self.assertEqual(self.r["stopAtTop"], "event:holiday")
        self.assertEqual(self.r["missingKeyDown"], "event:holiday")
        self.assertEqual(self.r["emptyDay"], "")

    def test_initial_selection(self):
        self.assertEqual(self.r["runningNow"], "event:early")
        self.assertEqual(self.r["nextUpcoming"], "event:late")
        self.assertEqual(self.r["afterLast"], "event:holiday")
        self.assertEqual(self.r["otherDay"], "event:holiday")

    def test_horizontal_keeps_height(self):
        self.assertEqual(self.r["closestToNoon"], "event:late")  # 14:00 is nearer than 09:00
        self.assertEqual(self.r["closestToTop"], "event:holiday")
        self.assertEqual(self.r["tieGoesEarlier"], "event:early")

    def test_resolve_after_refresh(self):
        self.assertEqual(self.r["keepExisting"], "event:late")
        self.assertEqual(self.r["replaceMissing"], "event:late")
        self.assertEqual(self.r["resolveEmpty"], "")

    def test_formatting(self):
        self.assertEqual(self.r["durations"], ["0 min", "1 h 30 min", "1 d 2 h"])
        self.assertEqual(self.r["states"], [
            {"state": "upcoming", "ms": 50}, {"state": "running", "ms": 50}, {"state": "past", "ms": 60}])
        self.assertEqual(
            self.r["linkified"],
            'See &lt;<a href="https://a.example/x?y=1&amp;z=2">https://a.example/x?y=1&amp;z=2</a>&gt;.<br>'
            'Then <a href="https://b.example/p">https://b.example/p</a>.')


if __name__ == "__main__":
    unittest.main()
