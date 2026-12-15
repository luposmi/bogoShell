#!/usr/bin/env python3
"""Check the overlay task killer's parsing and grouping of ps/top output headlessly with Node.

Run: python3 tests/test_process_groups.py
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parent.parent
LIBRARY = ROOT / "modules" / "ii" / "overlay" / "processes" / "process_groups.js"

HARNESS = r"""
const vm = require("vm");
const source = require("fs").readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "");
const lib = {};
vm.runInNewContext(source + "\nObject.assign(lib, { parse, group, filter, kib });", { lib });
const input = JSON.parse(require("fs").readFileSync(0, "utf8"));
const parsed = lib.parse(input.text);
console.log(JSON.stringify({
    pids: parsed.processes.map(p => p.pid),
    byCpu: lib.group(parsed, input.windows, "cpu"),
    byMemory: lib.group(parsed, input.windows, "memory").map(g => g.key),
    kib: ["123", "1.5m", "2g", "x"].map(lib.kib),
    search: Object.fromEntries(["", "isolated web", "BUILD cc1", "400", "fire docs", "nothing here"].map(query =>
        [query, lib.filter(lib.group(parsed, input.windows, "cpu"), query).map(g => g.key)])),
}));
"""

TOP_FRAME = """top - 14:00:{s} up 1 day,  1 user,  load average: 0.5, 0.4, 0.3
Tasks:   7 total,   1 running,   6 sleeping,   0 stopped,   0 zombie
%Cpu(s):  5.0 us,  1.0 sy,  0.0 ni, 94.0 id,  0.0 wa,  0.0 hi,  0.0 si,  0.0 st
KiB Mem :  32000000 total,  1000000 free,  9000000 used,  9000000 buff/cache
KiB Swap:         0 total,         0 free,         0 used.  20000000 avail Mem

    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
    100 main      20   0  500000 {r100} 1000 S {c100}   0.1   1:00.00 Hyprland
    200 main      20   0  900000  400000  1000 S   2.0   1.2   2:00.00 firefox
    201 main      20   0  800000  300000  1000 S  {c201}   0.9   0:30.00 Isolated Web Co
    300 main      20   0  100000   50000  1000 S   1.0   0.1   0:10.00 alacritty
    301 main      20   0   10000    5000  1000 S   0.0   0.0   0:00.10 zsh
    302 main      20   0  200000    1.5g  1000 R  90.0   4.8   0:05.00 cc1plus
    400 main      20   0   50000   20000  1000 S   0.5   0.1   0:01.00 syncthing
    900 main      20   0    7000    3000  1000 R   3.0   0.0   0:00.01 top
"""

PS = """    100       1 Hyprland
    200     100 firefox
    201     200 Isolated Web Co
    300     100 alacritty
    301     300 zsh
    302     301 cc1plus
    400       1 syncthing
    899     100 sh
    900     899 top
"""

# First frame: CPU since start (ignored); second: the current use
SAMPLE = PS + "--- 899\n" + TOP_FRAME.format(s="00", r100="99999", c100="50.0", c201="50.0") \
    + TOP_FRAME.format(s="01", r100="100000", c100="4.0", c201="15.0")

WINDOWS = [
    {"pid": 200, "class": "firefox", "title": "Docs", "address": "0xa"},
    {"pid": 300, "class": "Alacritty", "title": "build", "address": "0xb"},
    {"pid": 200, "class": "firefox", "title": "Second window", "address": "0xc"},
]


def run(text, windows):
    node = shutil.which("node")
    if not node:
        raise unittest.SkipTest("node is not installed")
    result = subprocess.run([node, "-e", HARNESS, str(LIBRARY)], input=json.dumps({"text": text, "windows": windows}),
                            capture_output=True, text=True, check=True)
    return json.loads(result.stdout)


class ProcessGroupsTest(unittest.TestCase):
    def test_sample(self):
        out = run(SAMPLE, WINDOWS)
        self.assertNotIn(900, out["pids"], "the probe's own top is left out")
        groups = {g["key"]: g for g in out["byCpu"]}
        self.assertEqual(set(groups), {"process:100", "window:200", "window:300", "process:400"})

        build = groups["window:300"]  # The terminal, its shell and the compiler running in it
        self.assertEqual((build["name"], build["count"], build["cpu"]), ("Alacritty", 3, 91.0))
        self.assertEqual(build["rss"], 50000 + 5000 + 1.5 * 1024 ** 2)  # 1.5g: GiB in KiB
        self.assertEqual(build["address"], "0xb")

        firefox = groups["window:200"]  # Uses the second frame's CPU, first window of the pid
        self.assertEqual((firefox["count"], firefox["cpu"], firefox["title"]), (2, 17.0, "Docs"))
        self.assertEqual(groups["process:100"]["cpu"], 4.0)

        self.assertTrue(groups["process:100"]["protected"], "Hyprland may not be ended")
        self.assertFalse(firefox["protected"])
        self.assertFalse(groups["process:400"]["protected"])

        self.assertEqual([g["key"] for g in out["byCpu"]][:2], ["window:300", "window:200"])
        self.assertEqual(out["byMemory"][:3], ["window:300", "window:200", "process:100"])
        self.assertEqual(out["kib"], [123, 1.5 * 1024, 2 * 1024 ** 2, 0])

        search = out["search"]  # Every word, case ignored, in name, title, pid or a member's name
        self.assertEqual(len(search[""]), 4)
        self.assertEqual(search["isolated web"], ["window:200"])
        self.assertEqual(search["BUILD cc1"], ["window:300"])
        self.assertEqual(search["400"], ["process:400"])
        self.assertEqual(search["fire docs"], ["window:200"])
        self.assertEqual(search["nothing here"], [])

    def test_live_output(self):
        """The real ps and top of this machine parse into a sane list"""
        text = subprocess.run(["sh", "-c", 'ps -u "$(id -u)" -o pid=,ppid=,comm=; echo "--- $$"; exec '
                               'top -b -n 2 -d 0.2 -e k -w 512 -u "$(id -u)" -o %CPU'],
                              capture_output=True, text=True, env={**os.environ, "LC_ALL": "C"}).stdout
        out = run(text, [])
        self.assertGreater(len(out["pids"]), 5)
        self.assertTrue(all(g["rss"] >= 0 and g["cpu"] >= 0 for g in out["byCpu"]))
        self.assertFalse(any(g["name"] == "top" for g in out["byCpu"]), "the probe's own top is left out")


if __name__ == "__main__":
    unittest.main()
