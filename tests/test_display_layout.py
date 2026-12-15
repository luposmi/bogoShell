#!/usr/bin/env python3
"""Unit tests for the displays widget's layout logic (modules/ii/overlay/displays/display_layout.js).

Run: python3 tests/test_display_layout.py (needs node)
"""

import json
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
LIBRARY = ROOT / "modules" / "ii" / "overlay" / "displays" / "display_layout.js"

HARNESS = r"""
const vm = require("vm");
const source = require("fs").readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "");
const context = { result: null, input: JSON.parse(require("fs").readFileSync(0, "utf8")) };
vm.runInNewContext(source + "\nresult = (function (L) {" + context.input.code + "})({ fromHyprland, snap, move, update, candidates, "
    + "cycleResolution, cycleRefresh, cycleScale, rotate, toggleDisabled, cycleMirror, extend, mirrorAll, only, same, "
    + "toLua, profileKey, toProfile, fromProfile, logicalSize, normalize });", context);
console.log(JSON.stringify(context.result));
"""


def monitor(id, name, width, height, x, y, modes, make="Make", model="Model", serial="", **extra):
    return {"id": id, "name": name, "description": f"{make} {model} {serial}".strip(), "make": make, "model": model,
            "serial": serial, "width": width, "height": height, "refreshRate": extra.pop("refreshRate", 60.003), "x": x, "y": y, "scale": 1,
            "transform": 0, "disabled": False, "mirrorOf": "none", "availableModes": modes,
            "currentFormat": "XRGB8888", "colorManagementPreset": "srgb", **extra}


LAPTOP = monitor(0, "eDP-1", 1920, 1200, 0, 0, ["1920x1200@60.00Hz", "1920x1080@60.00Hz", "1280x800@60.00Hz"],
                 make="Samsung Display Corp.", model="0x4208", currentFormat="XRGB2101010", colorManagementPreset="wide")
SCREEN = monitor(1, "DP-3", 2560, 1440, 1920, 0, ["2560x1440@144.00Hz", "2560x1440@59.95Hz", "1920x1080@60.00Hz"],
                 make="Dell Inc.", model="U2720Q", serial="ABC123", refreshRate=144.0)


def run(code, monitors=(LAPTOP, SCREEN)):
    node = shutil.which("node")
    if not node:
        raise unittest.SkipTest("node is not installed")
    result = subprocess.run([node, "-e", HARNESS, str(LIBRARY)], capture_output=True, text=True, check=True,
                            input=json.dumps({"code": code, "monitors": list(monitors)}))
    return json.loads(result.stdout)


def positions(entries):
    return {entry["name"]: (entry["x"], entry["y"]) for entry in entries}


class DisplayLayoutTest(unittest.TestCase):
    def test_read(self):
        entries = run("return L.fromHyprland(input.monitors);")
        laptop, screen = entries
        self.assertEqual(laptop["id"], "Samsung Display Corp. 0x4208")
        self.assertEqual(screen["id"], "Dell Inc. U2720Q ABC123")
        self.assertEqual(laptop["mode"], {"width": 1920, "height": 1200, "refresh": 60})  # The listed rate
        self.assertEqual((laptop["bitdepth"], laptop["cm"], screen["bitdepth"]), (10, "wide", 0))

    def test_moving(self):
        out = run("""const e = L.fromHyprland(input.monitors);
            return { left: L.move(e, 1, "left"), down: L.move(e, 1, "down"), up: L.move(e, 1, "up"),
                     drop: L.snap(e, 1, { x: 300, y: 1500 }), dropAbove: L.snap(e, 1, { x: 0, y: -1400 }) };""")
        self.assertEqual(positions(out["left"]), {"DP-3": (0, 0), "eDP-1": (2560, 0)}, "to the other side, normalized")
        # The screen is taller than the laptop: no lower spot beside it, so down is below it
        self.assertEqual(positions(out["down"]), {"eDP-1": (0, 0), "DP-3": (0, 1200)})
        self.assertEqual(positions(out["drop"]), {"eDP-1": (0, 0), "DP-3": (0, 1200)}, "dropped below the laptop")
        above = positions(out["dropAbove"])
        self.assertEqual(above["DP-3"], (0, 0))
        self.assertEqual(above["eDP-1"][1], 1440, "above: the laptop is below it")
        # Up from beside: the next spot up is centered beside the laptop
        self.assertEqual(positions(out["up"]), {"eDP-1": (0, 120), "DP-3": (1920, 0)})

    def test_changes_avoid_overlaps(self):
        out = run("""let e = L.fromHyprland(input.monitors);
            e = L.move(e, 0, "right"); // Laptop right of the screen: 2560
            const scaled = L.cycleScale(e, 1, 1); // Screen 1.25: 2048 wide, the laptop stays beside it
            const lower = L.cycleResolution(e, 1, 1); // Screen 1920x1080
            const rotated = L.rotate(e, 0);
            return { e, scaled, lower, rotated, sizes: rotated.map(L.logicalSize) };""")
        self.assertEqual(positions(out["e"]), {"DP-3": (0, 0), "eDP-1": (2560, 0)})
        self.assertEqual(out["scaled"][1]["scale"], 1.25)
        self.assertEqual(out["lower"][1]["mode"], {"width": 1920, "height": 1080, "refresh": 60})
        self.assertEqual(out["sizes"][0], {"width": 1200, "height": 1920}, "rotated by 90°")
        for key in ("scaled", "lower", "rotated"):
            a, b = [(e["x"], e["y"], *run_size(e)) for e in out[key]]
            self.assertFalse(a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3],
                             f"{key}: no overlap {a} {b}")

    def test_refresh_and_mirror_and_disable(self):
        out = run("""const e = L.fromHyprland(input.monitors);
            e[1].mode.refresh = 144;
            const refresh = L.cycleRefresh(e, 1, 1);
            const mirrored = L.cycleMirror(e, 0);
            const off = L.toggleDisabled(e, 0);
            const lastOff = L.toggleDisabled(off, 1);
            const back = L.toggleDisabled(off, 0);
            const unmirror = L.toggleDisabled(mirrored, 1); // The mirrored one is turned off
            return { refresh, mirrored, off, lastOff, back, unmirror, extend: L.extend(mirrored), mirrorAll: L.mirrorAll(e, 1), only: L.only(e, 0) };""")
        self.assertAlmostEqual(out["refresh"][1]["mode"]["refresh"], 59.95)
        self.assertEqual(out["mirrored"][0]["mirror"], "DP-3")
        self.assertEqual(positions(out["mirrored"])["DP-3"], (0, 0), "the remaining one moves to 0,0")
        self.assertTrue(out["off"][0]["disabled"])
        self.assertFalse(out["lastOff"][1]["disabled"], "the last monitor with a picture stays on")
        self.assertEqual(positions(out["back"]), {"DP-3": (0, 0), "eDP-1": (2560, 0)}, "turned on again at the right end")
        self.assertTrue(out["unmirror"][1]["disabled"] is False, "the only one with a picture stays on")
        self.assertEqual([(e["mirror"], e["disabled"]) for e in out["extend"]], [("", False), ("", False)])
        self.assertEqual(positions(out["extend"]), {"eDP-1": (0, 0), "DP-3": (1920, 0)})
        self.assertEqual([e["mirror"] for e in out["mirrorAll"]], ["DP-3", ""])
        self.assertEqual([e["disabled"] for e in out["only"]], [False, True])

    def test_lua_and_profiles(self):
        out = run("""const e = L.fromHyprland(input.monitors);
            const mirrored = L.cycleMirror(e, 0);
            const profile = L.toProfile(mirrored);
            // The same monitors on other ports
            const moved = L.fromHyprland(input.monitors.map(m => Object.assign({}, m, { name: m.name === "DP-3" ? "DP-4" : m.name })));
            return { lua: L.toLua(mirrored), changedOnly: L.toLua(mirrored, e), key: L.profileKey(e), profile, restored: L.fromProfile(moved, profile),
                     other: L.fromProfile(moved.slice(0, 1), profile), same: L.same(e, L.fromHyprland(input.monitors)),
                     differs: L.same(e, mirrored) };""")
        lines = out["lua"].splitlines()
        self.assertEqual(lines[0], 'hl.monitor({ output = "DP-3", mode = "2560x1440@144.00", position = "0x0", scale = 1, '
                                   'transform = 0, disabled = false, mirror = "", cm = "srgb" })')
        self.assertIn('output = "eDP-1"', lines[1])
        self.assertIn('mirror = "DP-3", bitdepth = 10, cm = "wide"', lines[1])
        self.assertEqual(lines[-1], 'return "ok"')
        self.assertEqual(len(out["changedOnly"].splitlines()), 3, "only the two changed monitors and the return")
        self.assertEqual(out["key"], "Dell Inc. U2720Q ABC123\nSamsung Display Corp. 0x4208")
        self.assertEqual(out["profile"][0]["mirror"], "Dell Inc. U2720Q ABC123", "mirrors are stored by id")
        self.assertEqual(out["restored"][0]["mirror"], "DP-4", "and found on their new port")
        self.assertIsNone(out["other"])
        self.assertTrue(out["same"])
        self.assertFalse(out["differs"])

    def test_single_monitor(self):
        out = run("""const e = L.fromHyprland(input.monitors);
            return { left: L.move(e, 0, "left"), off: L.toggleDisabled(e, 0), mirror: L.cycleMirror(e, 0) };""", (LAPTOP,))
        self.assertEqual(positions(out["left"]), {"eDP-1": (0, 0)})
        self.assertFalse(out["off"][0]["disabled"])
        self.assertEqual(out["mirror"][0]["mirror"], "")


def run_size(entry):
    width, height = entry["mode"]["width"] / entry["scale"], entry["mode"]["height"] / entry["scale"]
    return (round(height), round(width)) if entry["transform"] % 2 else (round(width), round(height))


if __name__ == "__main__":
    unittest.main()
