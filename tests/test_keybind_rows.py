#!/usr/bin/env python3
"""Check how the cheatsheet merges Hyprland binds into rows, headlessly with Node.

Run: python3 tests/test_keybind_rows.py
"""

import json
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parent.parent
LIBRARY = ROOT / "modules" / "ii" / "cheatsheet" / "keybind_rows.js"

HARNESS = r"""
const vm = require("vm");
const source = require("fs").readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "");
const lib = {};
vm.runInNewContext(source + "\nObject.assign(lib, { rows });", { lib });
const input = JSON.parse(require("fs").readFileSync(0, "utf8"));
console.log(JSON.stringify(lib.rows(input.binds, input.category)));
"""

SUPER, SHIFT, CTRL = 64, 1, 4


def rows(category, *binds):
    data = {"category": category,
            "binds": [{"modmask": m, "key": k, "description": f"{category}: {d}" if category else d} for m, k, d in binds]}
    result = subprocess.run([shutil.which("node"), "-e", HARNESS, str(LIBRARY)], input=json.dumps(data),
                            capture_output=True, text=True, check=True)
    return json.loads(result.stdout)


def short(result):
    """[(modmask, "key key / key", text)]"""
    return [(row["modmask"], " ".join(("/ " if key["alternative"] else "") + key["label"] for key in row["keys"]), row["text"])
            for row in result]


class KeybindRows(unittest.TestCase):
    def test_shifted_symbols_are_the_same_key(self):
        self.assertEqual(short(rows("Scrolling",
            (SUPER, "bracketleft", "Previous column width (1/3, 1/2, 2/3, full)"),
            (SUPER | SHIFT, "bracketleft", "Set column width to 50%"),
            (SUPER | SHIFT, "braceleft", "Set column width to 50%"),
            (SUPER | SHIFT, "bracketright", "Set column width to 100%"),
            (SUPER | SHIFT, "braceright", "Set column width to 100%"))), [
            (SUPER, "bracketleft", "Previous column width (1/3, 1/2, 2/3, full)"),
            (SUPER | SHIFT, "bracketleft", "Set column width to 50%"),
            (SUPER | SHIFT, "bracketright", "Set column width to 100%")])

    def test_directions(self):
        self.assertEqual(short(rows("Windows",
            (SUPER, "left", "Focus left"), (SUPER, "H", "Focus left"),
            (SUPER, "right", "Focus right"), (SUPER, "L", "Focus right"),
            (SUPER, "up", "Focus up (previous tab)"), (SUPER, "K", "Focus up (previous tab)"),
            (SUPER, "down", "Focus down (next tab)"), (SUPER, "J", "Focus down (next tab)"),
            (SUPER | SHIFT, "left", "Focus left"))), [
            (SUPER, "left right / H L", "Focus left/right"),
            (SUPER, "up / K", "Focus up (previous tab)"),
            (SUPER, "down / J", "Focus down (next tab)"),
            (SUPER | SHIFT, "left", "Focus left")])

    def test_directions_that_do_different_things_stay(self):
        self.assertEqual(short(rows("Scrolling",
            (SUPER | CTRL, "down", "Stack window into neighbouring column"), (SUPER | CTRL, "J", "Stack window into neighbouring column"),
            (SUPER | CTRL, "up", "Move window to its own column"), (SUPER | CTRL, "K", "Move window to its own column"))), [
            (SUPER | CTRL, "down / J", "Stack window into neighbouring column"),
            (SUPER | CTRL, "up / K", "Move window to its own column")])

    def test_numbers(self):
        binds = []
        for number in range(1, 11):
            binds += [(SUPER, str(number % 10), f"Switch to workspace {number}"),
                      (SUPER | SHIFT, str(number % 10), f"Move window to workspace {number}")]
        result = rows("Workspaces", *binds)
        self.assertEqual(short(result), [
            (SUPER, "1…0", "Switch to workspace 1–10"),
            (SUPER | SHIFT, "1…0", "Move window to workspace 1–10")])
        self.assertEqual(result[0]["keys"][0]["ids"], [str(number % 10) for number in range(1, 11)])

    def test_other_binds_are_unchanged(self):
        self.assertEqual(short(rows("Media",
            (0, "XF86AudioNext", "Next track"), (SHIFT, "XF86AudioRaiseVolume", "Next track"),
            (SUPER, "F6", "Brightness +10%"), (SUPER, "S", "Toggle right sidebar"))), [
            (0, "XF86AudioNext", "Next track"), (SHIFT, "XF86AudioRaiseVolume", "Next track"),
            (SUPER, "F6", "Brightness +10%"), (SUPER, "S", "Toggle right sidebar")])

    def test_uncategorized(self):
        self.assertEqual(short(rows("", (SUPER, "Z", "Something"))), [(SUPER, "Z", "Something")])


if __name__ == "__main__":
    unittest.main()
