#!/usr/bin/env python3
"""Unit tests for the network panel's nmcli parsing (services/network/network_parse.js).

Run: python3 tests/test_network_parse.py (needs node)
The input is made-up nmcli output in the format of NetworkManager 1.5x.
"""

import json
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
LIBRARY = ROOT / "services" / "network" / "network_parse.js"

HARNESS = r"""
const vm = require("vm");
const source = require("fs").readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "");
const context = { result: null, input: JSON.parse(require("fs").readFileSync(0, "utf8")) };
vm.runInNewContext(source + "\nresult = (function (P) {" + context.input.code + "})({ splitTerse, connections, "
    + "vpnUsernames, vpnError, details, band, pingTime, rate });", context);
console.log(JSON.stringify(context.result));
"""


def run(code, **data):
    node = shutil.which("node")
    if not node:
        raise unittest.SkipTest("node is not installed")
    result = subprocess.run([node, "-e", HARNESS, str(LIBRARY)], capture_output=True, text=True, check=True,
                            input=json.dumps({"code": code, **data}))
    return json.loads(result.stdout)


CONNECTIONS = """Home\\:Net:3c1f0a52-0000-4000-8000-000000000001:802-11-wireless:yes:yes:wlo1:activated
Cafe:3c1f0a52-0000-4000-8000-000000000002:802-11-wireless:no:no::
KIT:3c1f0a52-0000-4000-8000-000000000003:vpn:no:yes:wlo1:activated
Lab:3c1f0a52-0000-4000-8000-000000000004:wireguard:no:no::
lo:3c1f0a52-0000-4000-8000-000000000005:loopback:yes:yes:lo:activated
"""

DETAILS = """full
--- device
GENERAL.DEVICE:wlo1
GENERAL.TYPE:wifi
GENERAL.CONNECTION:Home:Net
IP4.ADDRESS[1]:192.0.2.23/24
IP4.GATEWAY:192.0.2.1
IP4.DNS[1]:192.0.2.1
IP4.DNS[2]:198.51.100.53
IP6.ADDRESS[1]:2001:db8::23/64
IP6.ADDRESS[2]:fe80::1/64
--- wifi
*:Home\\:Net:36:5180 MHz:78:WPA2 WPA3
"""


class NetworkParseTest(unittest.TestCase):
    def test_split_terse(self):
        self.assertEqual(run('return P.splitTerse(input.line)', line="a\\:b:c\\\\d:"), ["a:b", "c\\d", ""])

    def test_connections(self):
        out = run('return P.connections(input.text)', text=CONNECTIONS)
        self.assertEqual([c["name"] for c in out], ["Home:Net", "Cafe", "KIT", "Lab"], "loopback is left out")
        home, cafe, kit, lab = out
        self.assertTrue(home["active"] and home["autoconnect"] and home["device"] == "wlo1")
        self.assertFalse(cafe["active"] or cafe["autoconnect"])
        self.assertEqual((kit["type"], kit["active"]), ("vpn", True))
        self.assertEqual(lab["type"], "wireguard")

    def test_vpn_usernames(self):
        text = ("uuid-1\tca = /home/u/.cert/ca.pem, connection-type = password, username = jdoe, remote = vpn.example.org\n"
                "uuid-2\tconnection-type = tls, remote = other.example.org\n"
                "uuid-3\tusername = , remote = x\n")
        self.assertEqual(run('return P.vpnUsernames(input.text)', text=text), {"uuid-1": "jdoe"})

    def test_vpn_error(self):
        out = run('return P.vpnError(input.text)',
                  text="Error: Connection activation failed: Secrets were required, but not provided\n")
        self.assertTrue(out["needsLogin"])
        self.assertEqual(out["message"], "Secrets were required, but not provided")
        out = run('return P.vpnError(input.text)', text="Error: Connection activation failed: The VPN service stopped unexpectedly\n")
        self.assertFalse(out["needsLogin"])
        self.assertEqual(out["message"], "The VPN service stopped unexpectedly")
        self.assertEqual(run('return P.vpnError("")')["message"], "Failed")

    def test_details(self):
        out = run('return P.details(input.text)', text=DETAILS)
        self.assertEqual(out["connectivity"], "full")
        d = out["details"]
        self.assertEqual((d["device"], d["type"], d["connection"]), ("wlo1", "wifi", "Home:Net"))
        self.assertEqual(d["addresses"], ["192.0.2.23/24"])
        self.assertEqual(d["gateway"], "192.0.2.1")
        self.assertEqual(d["dns"], ["192.0.2.1", "198.51.100.53"])
        self.assertEqual(d["addresses6"], ["2001:db8::23/64"], "link-local addresses are left out")
        self.assertEqual(out["accessPoint"], {"ssid": "Home:Net", "channel": 36, "frequency": 5180, "signal": 78,
                                              "security": "WPA2 WPA3"})
        empty = run('return P.details("unknown\\n--- device\\n--- wifi\\n")')
        self.assertEqual((empty["connectivity"], empty["details"], empty["accessPoint"]), ("unknown", {}, None))

    def test_band_ping_rate(self):
        self.assertEqual(run('return [2412, 5180, 5955, 0].map(P.band)'), ["2.4 GHz", "5 GHz", "6 GHz", ""])
        self.assertEqual(run('return P.pingTime("rtt min/avg/max/mdev = 3.120/3.456/3.789/0.100 ms")'), 3)
        self.assertEqual(run('return P.pingTime("1 packets transmitted, 0 received, 100% packet loss, time 0ms")'), -1)
        self.assertEqual(run('return [0, 999, 1500, 25000, 1234567].map(P.rate)'),
                         ["0 B/s", "999 B/s", "1.5 kB/s", "25 kB/s", "1.2 MB/s"])


if __name__ == "__main__":
    unittest.main()
