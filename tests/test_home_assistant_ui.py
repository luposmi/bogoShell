#!/usr/bin/env python3
"""Run the Home Assistant widget against a fake Home Assistant on an active Wayland desktop.

Run: python3 tests/test_home_assistant_ui.py [screenshot-dir]
Uses temporary XDG directories and an injected token: the real keyring, config and lights are untouched.
"""

import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TESTS = Path(__file__).resolve().parent


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def main():
    if not os.environ.get("WAYLAND_DISPLAY"):
        raise SystemExit("This UI check requires an active Wayland desktop.")
    with tempfile.TemporaryDirectory(prefix="home-assistant-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "home-assistant.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        port = free_port()
        log = work / "requests.jsonl"
        screenshots = Path(sys.argv[1]) if len(sys.argv) > 1 else work
        screenshots.mkdir(parents=True, exist_ok=True)
        environment.update(TEST_HA_URL=f"http://127.0.0.1:{port}", TEST_OUT_DIR=str(screenshots))

        server = subprocess.Popen([sys.executable, str(TESTS / "fake_home_assistant.py"), str(port), str(log)],
                                  stdout=subprocess.PIPE, text=True)
        try:
            assert server.stdout.readline().strip() == "ready"
            result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                    env=environment, capture_output=True, text=True, timeout=60)
        finally:
            server.terminate()
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output

        requests = [json.loads(line) for line in log.read_text().splitlines()]
        calls = [(r["service"], r["target"]["entity_id"], r.get("service_data", {}).get("brightness_pct"))
                 for r in requests if r["type"] == "call_service"]
        assert ("turn_on", "light.bedroom_lights", None) in calls, calls
        assert ("turn_on", "light.bed_dimmable_light", 60) in calls, calls
        assert ("turn_on", "light.bed_dimmable_light", 100) in calls, calls
        assert ("turn_on", "light.bed_dimmable_light", 61) in calls, "Ctrl+L steps 1 %"
        assert ("turn_off", "light.bed_dimmable_light", None) in calls, calls
        assert not any(entity == "light.kitchen_dimmable_light" for _, entity, _ in calls), "unavailable light was called"
        tokens = [r["access_token"] for r in requests if r["type"] == "auth"]
        assert tokens == ["test-token", "wrong"], f"one login per token, no reconnect loop: {tokens}"
        subscribe = next(r for r in requests if r["type"] == "subscribe_entities")
        assert subscribe["entity_ids"] == ["light.bedroom_lights", "light.bed_dimmable_light", "light.kitchen_dimmable_light", "light.test_group", "light.slow_light"]
        slow = [(service, percent) for service, entity, percent in calls if entity == "light.slow_light"]
        assert slow == [("turn_on", 90), ("turn_off", None)], f"delayed light: one command for 20..90 %, toggle cancels the waiting one: {slow}"
        group_calls = [percent for _, entity, percent in calls if entity == "light.test_group"]
        assert group_calls == [60], f"a group gets one command on release, none while dragging: {group_calls}"
        print("PASS: Home Assistant widget (auth, live states, toggle, dimming, groups, delayed light, unavailable light, rejected token)")


if __name__ == "__main__":
    main()
