#!/usr/bin/env python3
"""Check the small Today preview's time scale with Node, without a desktop or calendar."""

from pathlib import Path
import shutil
import subprocess
import unittest

LIBRARY = Path(__file__).resolve().parents[1] / "modules/ii/sidebarRight/calendar/today_layout.js"

CHECKS = r"""
const assert = require("node:assert/strict");
const event = (displayStartMin, displayEndMin) => ({ displayStartMin, displayEndMin });
const preview = (start, ...events) => layout(start, events, 34, 20);
const gaps = day => day.gaps.map(gap => [gap.start, gap.end]);

// Morning meeting, long break, afternoon appointment — stops after the last appointment (no trailing midnight gap).
const day = preview(540, event(540, 600), event(990, 1050));
assert.deepEqual(gaps(day), [[600, 990]]);
assert.equal(day.endMinute, 1050);
assert.equal(day.hours, 2);
for (const scale of [34, 45, 56]) {
    const y = minute => offsetFor(day, minute, scale);
    assert.equal(y(560), scale / 3); // Today's current-time marker at 09:20
    assert.equal(y(990) - y(600), 24);
    assert.equal(y(1050) - y(990), scale);
    assert.equal(y(1050), day.hours * scale + day.fixedHeight);
}

// The inner appointment ends first. The following four hours stay proportional, and the timeline stops at 1150.
const overlap = preview(420, event(420, 840), event(480, 530), event(1080, 1150));
assert.deepEqual(gaps(overlap), []);
assert.equal(overlap.endMinute, 1150);
assert.equal(offsetFor(overlap, 1080, 34) - offsetFor(overlap, 840, 34), 4 * 34);

// A short final event gets tail clearance so its full minimum height stays visible.
const short = preview(560, event(801, 811));
assert.deepEqual(gaps(short), [[560, 801]]);
assert.equal(short.endMinute, 811);
assert.equal(offsetFor(short, 801, 34), 24);
assert.ok(short.hours * 34 + short.fixedHeight >= 24 + 20);

// A continuing appointment stops at its end; no events means no timeline.
const continuing = preview(360, event(0, 800));
assert.deepEqual(gaps(continuing), []);
assert.equal(continuing.endMinute, 800);
assert.deepEqual(gaps(preview(360)), []);
assert.equal(preview(360).hours, 0);
"""


@unittest.skipUnless(shutil.which("node"), "node is required for this test")
class TodayPreviewTest(unittest.TestCase):
    def test_compressed_timeline(self):
        source = LIBRARY.read_text().removeprefix(".pragma library")
        subprocess.run(["node", "-e", source + CHECKS], check=True)


if __name__ == "__main__":
    unittest.main()
