#!/usr/bin/env python3
"""Check that open menus lie above each other, and get clicks, in the order of MenuFocus.stack (menu-stack.qml).

Run: python3 tests/nested.py exec python3 tests/test_menu_stack_ui.py
It clicks, so use the test session. Needs grim, Pillow, and the dotfiles' scroll-limiter plugin from version 1.10 in
that session, which nested.py does not load; without it only the selected menu is checked.
"""

import io
import json
import os
from pathlib import Path
import random
import shutil
import subprocess
import sys
import tempfile
import time

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
TESTS = Path(__file__).resolve().parent
COLORS = {(255, 0, 0): "red", (0, 255, 0): "green", (0, 0, 255): "blue", (255, 255, 0): "yellow",
          (255, 255, 255): "notification", (255, 0, 255): "session"}
NAMES = ["red", "green", "blue", "yellow"]
# Points and the menus there
POINTS = {(810, 480): NAMES, (800, 360): ["red", "green"], (660, 500): ["red", "blue"],
          (960, 500): ["green", "yellow"], (800, 660): ["blue", "yellow"], (620, 320): ["red"], (1000, 700): ["yellow"]}
ABOVE = {(760, 460): "notification", (860, 560): "session"}


def main():
    if not os.environ.get("WAYLAND_DISPLAY") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise SystemExit("This UI check requires an active Hyprland session.")
    with tempfile.TemporaryDirectory(prefix="menu-stack-ui-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(TESTS / "menu-stack.qml", work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        with (work / "log").open("w") as log:
            shell = subprocess.Popen([shutil.which("qs"), "-p", str(work), "--no-color"], env=environment, stdout=log, stderr=log)
        try:
            check(work, environment)
        except BaseException:
            print((work / "log").read_text()[-2000:], file=sys.stderr)
            raise
        finally:
            shell.terminate()
            shell.wait(10)


def check(work, environment):
    def call(function, *arguments):
        return subprocess.run(["qs", "-p", str(work), "ipc", "call", "menuStackTest", function, *arguments],
                              env=environment, capture_output=True, text=True).stdout.strip()

    def state():
        answer = call("state")
        return json.loads(answer) if answer.startswith("{") else {} # Not started yet

    def shown(points):
        """What can be seen there."""
        picture = Image.open(io.BytesIO(subprocess.run(["grim", "-g", "600,300 420x420", "-"], capture_output=True, check=True).stdout)).convert("RGB")
        scale = picture.width / 420
        return {point: COLORS.get(picture.getpixel((int((point[0] - 600) * scale), int((point[1] - 300) * scale)))) for point in points}

    def clicked(point):
        call("clear")
        subprocess.run([sys.executable, str(TESTS / "virtual_input.py"), "click", str(point[0] + 8), str(point[1] + 8)], check=True) # Beside what is looked at
        time.sleep(0.05)
        return state()["hit"]

    def expected(stack):
        order = [name for name in NAMES if name in stack]
        order.sort(key=stack.index)
        return {point: next((name for name in reversed(order) if name in there), None) for point, there in POINTS.items()}

    def verify(what, order=None):
        order = order or state()["stack"]
        wanted = {point: name for point, name in expected(order).items() if name} | ABOVE
        end = time.monotonic() + 2
        while (seen := shown(wanted)) != wanted and time.monotonic() < end:
            time.sleep(0.05)
        assert seen == wanted, f"{what}, with {order}: seen {seen}, wanted {wanted}"

    end = time.monotonic() + 15
    while not state() and time.monotonic() < end:
        time.sleep(0.2)
    time.sleep(1)
    subprocess.run([sys.executable, str(TESTS / "virtual_input.py"), "pointer", "300", "900"], check=True)
    ordered = state()["ordered"]
    if not ordered:
        for name in NAMES:
            call("open", name)
        time.sleep(0.8)
        call("raise", "green")
        time.sleep(0.4)
        seen = shown([(810, 480)])
        assert list(seen.values()) == ["green"], f"the selected menu is on top: {seen}"
        print("PASS: the selected menu is above the others (without the plugin, their order is not kept)")
        return

    for count, name in enumerate(NAMES, 1):
        call("open", name)
        assert state()["stack"] == NAMES[:count]
        verify(f"opened {name}")
    # Each click goes to the highest menu there, and raises it above all others, which keep their order
    random.seed(4)
    points = list(POINTS) * 3 + list(ABOVE) * 2
    random.shuffle(points)
    for point in points:
        before = state()["stack"]
        hit = clicked(point)
        if point in ABOVE:
            assert hit == ABOVE[point] and state()["stack"] == before, f"{point}: {hit} was clicked, not {ABOVE[point]}"
        else:
            wanted = expected(before)[point]
            assert hit == wanted, f"{point} with {before}: {hit} was clicked, not {wanted}"
            assert state()["stack"] == [name for name in before if name != wanted] + [wanted]
        verify(f"clicked {hit}")
    # From the keyboard, the lowest and one from the middle. The pointer rests above all four: what it is on changes as well.
    for index in (0, 1, 2, 0, 1):
        before = state()["stack"]
        subprocess.run([sys.executable, str(TESTS / "virtual_input.py"), "pointer", "818", "488"], check=True)
        call("raise", before[index])
        after = state()["stack"]
        assert after == [name for name in before if name != before[index]] + [before[index]]
        verify(f"raised {before[index]}")
        assert clicked((810, 480)) == before[index]
    # Quickly in a row
    for _ in range(4):
        for _ in range(12):
            name = random.choice(NAMES)
            call(random.choice(["raise", "open", "close"]) if len(state()["stack"]) > 2 else "open", name)
        verify("many at once")
    for name in NAMES:
        call("open", name)
    # One that is closing stays where it was until it is gone
    before = state()["stack"]
    call("leave", before[1])
    time.sleep(0.2)
    verify("one in the middle slides out", before)
    call("close", before[1])
    verify("it is gone")
    call("open", before[1])
    verify("and open again")
    for name in NAMES:
        call("close", name)
    assert state()["stack"] == []
    print("PASS: menus are seen and clicked in the order of the stack, below notifications and the session screen")


if __name__ == "__main__":
    main()
