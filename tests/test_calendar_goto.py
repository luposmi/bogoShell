#!/usr/bin/env python3
"""Check the calendar's "go to day" parsing (G, then MMDD or MDD) headlessly with Node.

Run: python3 tests/test_calendar_goto.py
"""

import json
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parent.parent
LIBRARY = ROOT / "modules" / "common" / "widgets" / "calendar_goto.js"

HARNESS = r"""
const vm = require("vm");
const source = require("fs").readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "");
const lib = {};
vm.runInNewContext(source + "\nObject.assign(lib, { parse, fields, nextDayOfMonth });", { lib });
const day = d => d ? `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}` : null;
const cases = JSON.parse(process.argv[2]);
const out = {};
for (const [today, digits] of cases) {
    const [y, m, d] = today.split("-").map(Number);
    const r = lib.parse(digits, new Date(y, m - 1, d));
    out[today + " " + digits] = r.complete ? (day(r.date) ?? "invalid") : "incomplete";
}
out.next = JSON.parse(process.argv[3]).map(([today, digits]) => {
    const [y, m, d] = today.split("-").map(Number);
    return day(lib.nextDayOfMonth(digits, new Date(y, m - 1, d))) ?? "none";
});
out.fields = ["", "1", "12", "121", "3", "31"].map(d => lib.fields(d).map(f => f.digit || f.placeholder.toLowerCase()).join(""));
console.log(JSON.stringify(out));
"""

CASES = {
    # December 2026: October and November behind, December to September ahead
    ("2026-12-15", "1015"): "2026-10-15",
    ("2026-12-15", "1124"): "2026-11-24",
    ("2026-12-15", "1224"): "2026-12-24",
    ("2026-12-15", "0105"): "2027-01-05",
    ("2026-12-15", "915"): "2027-09-15",
    ("2026-12-15", "301"): "2027-03-01",
    # Not a day
    ("2026-12-15", "231"): "invalid",
    ("2026-12-15", "0229"): "invalid",  # 2027 is no leap year
    ("2026-12-15", "1301"): "invalid",
    ("2026-12-15", "1000"): "invalid",
    ("2026-12-15", "0010"): "invalid",
    # Still typing
    ("2026-12-15", ""): "incomplete",
    ("2026-12-15", "1"): "incomplete",
    ("2026-12-15", "12"): "incomplete",
    ("2026-12-15", "123"): "incomplete",
    ("2026-12-15", "31"): "incomplete",
    # Other current months
    ("2027-01-10", "1105"): "2026-11-05",  # two months back crosses the year
    ("2027-01-10", "1005"): "2027-10-05",  # nine months ahead
    ("2027-03-10", "0105"): "2027-01-05",
    ("2027-03-10", "1215"): "2027-12-15",
    ("2028-01-05", "229"): "2028-02-29",  # leap year
}


# G, one or two digits, Enter: the next day with that day of month (today included)
NEXT_DAY = {
    ("2026-12-15", "24"): "2026-12-24",
    ("2026-12-15", "15"): "2026-12-15",
    ("2026-12-15", "10"): "2027-01-10",
    ("2026-12-15", "3"): "2027-01-03",
    ("2026-12-15", "03"): "2027-01-03",
    ("2027-01-31", "30"): "2027-03-30",  # February has no 30th
    ("2027-01-31", "31"): "2027-01-31",
    ("2027-02-01", "31"): "2027-03-31",
    ("2026-12-15", "0"): "none",
    ("2026-12-15", "32"): "none",
    ("2026-12-15", "123"): "none",
}


class CalendarGotoTest(unittest.TestCase):
    def test_parse_and_fields(self):
        node = shutil.which("node")
        if not node:
            self.skipTest("node is not installed")
        cases = [list(key) for key in CASES]
        next_cases = [list(key) for key in NEXT_DAY]
        out = json.loads(subprocess.run([node, "-e", HARNESS, str(LIBRARY), json.dumps(cases), json.dumps(next_cases)],
                                        capture_output=True, text=True, check=True).stdout)
        for (today, digits), expected in CASES.items():
            self.assertEqual(out[f"{today} {digits}"], expected, f"today {today}, typed {digits!r}")
        for (today, digits), expected, got in zip(NEXT_DAY, NEXT_DAY.values(), out["next"]):
            self.assertEqual(got, expected, f"today {today}, typed {digits!r} and Enter")
        self.assertEqual(out["fields"], ["mmdd", "1mdd", "12dd", "121d", "3dd", "31d"])


if __name__ == "__main__":
    unittest.main()
