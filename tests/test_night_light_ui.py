#!/usr/bin/env python3
"""Drive the night light panel by keyboard and mouse (night-light.qml).

Run: python3 tests/nested.py exec python3 tests/test_night_light_ui.py [screenshot-dir]
Config goes to temporary XDG directories. Everything for hyprsunset goes to a stand-in that only writes
down what it was asked, so the schedule can turn the light on and off without reaching any screen.
"""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TESTS = Path(__file__).resolve().parent
STAND_IN = """#!/bin/sh
if [ "${0##*/}" = hyprsunset ] || [ "$1" = hyprsunset ]; then
    echo "$*" >> "$HYPRSUNSET_LOG"
    exit 1
fi
exec "$REAL_HYPRCTL" "$@"
"""


def main():
    if not os.environ.get("WAYLAND_DISPLAY") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise SystemExit("This UI check requires an active Hyprland session.")
    with tempfile.TemporaryDirectory(prefix="night-light-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "night-light.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        screenshots = Path(sys.argv[1]) if len(sys.argv) > 1 else work
        screenshots.mkdir(parents=True, exist_ok=True)
        environment["TEST_OUT_DIR"] = str(screenshots)
        (work / "bin").mkdir()
        for name in ("hyprctl", "hyprsunset"):
            (work / "bin" / name).write_text(STAND_IN)
            (work / "bin" / name).chmod(0o755)
        asked = work / "hyprsunset.log"
        asked.touch()
        environment.update(PATH=f"{work / 'bin'}:{environment['PATH']}", HYPRSUNSET_LOG=str(asked),
                           REAL_HYPRCTL=shutil.which("hyprctl"))
        result = subprocess.run([shutil.which("qs"), "-p", str(work), "--no-color"],
                                env=environment, capture_output=True, text=True, timeout=60)
        output = result.stdout + result.stderr
        assert "PASS:" in output and "FAIL:" not in output, output
        problems = [line for line in output.splitlines() if "nightLight/" in line or "Hyprsunset.qml" in line]
        assert not problems, "\n".join(problems)
        # The settings of the light itself: the chosen 6500 K while it is on, 6000 K while it is off
        temperatures = [line.split()[-1] for line in asked.read_text().splitlines() if line.startswith("hyprsunset temperature ")]
        assert temperatures[-1] == "6000" and "6500" in temperatures, temperatures
        print(next(line for line in output.splitlines() if "PASS:" in line).split("PASS: ", 1)[1])


if __name__ == "__main__":
    main()
