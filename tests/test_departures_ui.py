#!/usr/bin/env python3
"""Run the departures widget and its bar indicator against a fake KVV journey planner.

Run: python3 tests/test_departures_ui.py [screenshot-dir]
The fake (fake_efa.py) answers with recorded timetables moved to the current time; nothing goes
to the real journey planner. Favorites go to a temporary state directory.
"""

import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
TESTS = Path(__file__).resolve().parent


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def main():
    if not os.environ.get("WAYLAND_DISPLAY") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise SystemExit("This UI check requires an active Hyprland session.")
    with tempfile.TemporaryDirectory(prefix="departures-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "departures.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        port = free_port()
        log = work / "requests.jsonl"
        log.touch()
        screenshots = Path(sys.argv[1]) if len(sys.argv) > 1 else work
        screenshots.mkdir(parents=True, exist_ok=True)
        environment.update(TEST_EFA_URL=f"http://127.0.0.1:{port}", TEST_OUT_DIR=str(screenshots))
        server = subprocess.Popen([sys.executable, str(TESTS / "fake_efa.py"), str(port), str(log)])
        try:
            time.sleep(0.5)
            result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                    env=environment, capture_output=True, text=True, timeout=90)
        finally:
            server.terminate()
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output

        requests = [json.loads(line) for line in log.read_text().splitlines()]
        trips = [r for r in requests if r["path"].endswith("XSLT_TRIP_REQUEST2")]
        assert len({(r["name_origin"], r["name_destination"]) for r in trips}) == 2, "both ways were asked for"
        assert all(r["useRealtime"] == "1" for r in trips)
        favorites = json.loads(next((work / "state").rglob("transit.json")).read_text())
        assert len(favorites["routes"]) == 1 and favorites["routes"][0]["walk"] == 2, favorites
        assert favorites["stations"] == [], "the station was not starred: it is not kept"
        print(next(line for line in output.splitlines() if "PASS:" in line).split("PASS: ", 1)[1])


if __name__ == "__main__":
    main()
