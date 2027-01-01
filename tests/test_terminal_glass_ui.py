#!/usr/bin/env python3
"""Check which background real Alacritty windows get, and that they are only told about changes.

Run: python3 tests/nested.py exec python3 tests/test_terminal_glass_ui.py
Opens and closes terminals on workspaces 2 (with gaps) and 7 (without), so it refuses to run on the desktop.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
ALACRITTY = shutil.which("alacritty")
OWN = ("#000000", 1)


def hyprctl(*arguments):
    return json.loads(subprocess.run(["hyprctl", "-j", *arguments], capture_output=True, text=True, check=True).stdout)


def dispatch(action):
    output = subprocess.run(["hyprctl", "repl", f"hl.dispatch(hl.dsp.{action})"], capture_output=True, text=True, check=True).stdout
    assert not output.startswith("error"), output


def background(pid):
    socket = f"{os.environ['XDG_RUNTIME_DIR']}/Alacritty-{os.environ['WAYLAND_DISPLAY']}-{pid}.sock"
    config = json.loads(subprocess.run([ALACRITTY, "msg", "-s", socket, "get-config", "-w", "-1"],
                                       capture_output=True, text=True, check=True).stdout)
    return config["colors"]["primary"]["background"], round(config["window"]["opacity"], 2)


def main():
    if os.environ.get("XDG_RUNTIME_DIR", "").startswith("/run/user/"):
        raise SystemExit("Run this in the test session: python3 tests/nested.py exec python3 tests/test_terminal_glass_ui.py")
    subprocess.run(["pkill", "-x", "qs"]) # The session's own shell would send the same
    terminals = []
    with tempfile.TemporaryDirectory(prefix="terminal-glass-") as temporary:
        work = Path(temporary)
        for name in ("modules", "services", "scripts", "GlobalStates.qml"):
            (work / name).symlink_to(ROOT / name)
        shutil.copy(Path(__file__).with_name("terminal-glass.qml"), work / "shell.qml")
        environment = dict(os.environ)
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        theme = work / "state/quickshell/user/generated/colors.json"
        theme.parent.mkdir(parents=True)
        theme.write_text('{"surface_container_lowest": "#101820"}')
        config = work / "alacritty.toml"
        config.write_text('[colors.primary]\nbackground = "#000000"\n')
        # Records what the shell sends, and sends it
        sent = work / "sent"
        sent.touch()
        (work / "bin").mkdir()
        (work / "bin/alacritty").write_text(f'#!/bin/sh\necho "$*" >> "{sent}"\n"{ALACRITTY}" "$@" 2>> "{work}/errors"\n'
                                            f'code=$?; [ $code = 0 ] || echo "exit $code" >> "{work}/errors"; exit $code\n')
        (work / "bin/alacritty").chmod(0o755)
        environment["PATH"] = f"{work / 'bin'}:{environment['PATH']}"

        def open_terminal(workspace):
            dispatch(f'focus({{ workspace = "{workspace}" }})')
            terminal = subprocess.Popen([ALACRITTY, "--config-file", str(config), "-e", "sleep", "600"],
                                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            terminals.append(terminal)
            expect(lambda: any(w["pid"] == terminal.pid for w in hyprctl("clients")), "a terminal's window")
            return terminal.pid

        def expect(condition, what):
            end = time.monotonic() + 8
            while not condition():
                assert time.monotonic() < end, f"{what}\nSent:\n{sent.read_text()}"
                time.sleep(0.05)

        def expect_backgrounds(what, **expected):
            expect(lambda: all(background(pids[name]) == value for name, value in expected.items()),
                   f"{what}: expected {expected}")
            print(f"  {what}")

        def messages(name):
            return [line for line in sent.read_text().splitlines() if f"-{pids[name]}.sock" in line]

        shell = None
        try:
            glass = ("#000000", 0.56)
            pids = {"first": open_terminal(2)}
            shell = subprocess.Popen([shutil.which("qs"), "-p", str(work), "--no-color"], env=environment,
                                     stdout=(work / "log").open("w"), stderr=subprocess.STDOUT)
            expect(lambda: len(messages("first")) == 1, "the first message")
            expect_backgrounds("a lone terminal that fills the workspace is opaque", first=OWN)
            pids["second"] = open_terminal(2)
            expect_backgrounds("two with gaps are glass", first=glass, second=glass)
            dispatch('window.fullscreen({ mode = "fullscreen", action = "set" })')
            expect_backgrounds("one in fullscreen makes the workspace opaque", first=OWN, second=OWN)
            dispatch('window.fullscreen({ mode = "fullscreen", action = "unset" })')
            expect_backgrounds("and glass again afterwards", first=glass, second=glass)

            pids["other"] = open_terminal(7)
            expect_backgrounds("another workspace has its own state", first=glass, second=glass, other=OWN)
            dispatch('window.float({ action = "set" })')
            expect_backgrounds("a floating terminal shows the wallpaper", other=glass)
            dispatch('window.float({ action = "unset" })')
            expect_backgrounds("and is opaque when it is tiled again", other=OWN)

            before = sent.read_text()
            for workspace in (2, 7, 2, 7, 2):
                dispatch(f'focus({{ workspace = "{workspace}" }})')
                time.sleep(0.2)
            time.sleep(0.5)
            assert sent.read_text() == before, "Sent something without a change:\n" + sent.read_text()[len(before):]
            print("  nothing is sent when only the focus changes")

            before = sent.read_text()
            theme.write_text('{"surface_container_lowest": "#201810"}')
            time.sleep(0.4)
            theme.write_text('{"surface_container_lowest": "#ffffff"}')
            time.sleep(0.4)
            assert sent.read_text() == before, "Theme tint was sent to terminal:\n" + sent.read_text()[len(before):]
            expect_backgrounds("theme changes do not tint terminals", first=glass, second=glass, other=OWN)

            count = len(messages("second"))
            terminals[1].terminate()
            terminals[1].wait()
            expect_backgrounds("closing one of two makes the other opaque", first=OWN)
            time.sleep(0.5)
            assert len(messages("second")) == count, "Sent something to a closed terminal"

            # A terminal without a socket is asked once, and does not hold up the others
            config.write_text(config.read_text() + "[general]\nipc_socket = false\n")
            pids["silent"] = open_terminal(2)
            expect_backgrounds("one without a socket does not hold up the others", first=glass)
            dispatch('focus({ workspace = "7" })')
            time.sleep(0.5)
            assert len(messages("silent")) == 1, messages("silent")
            errors = (work / "errors").read_text().splitlines()
            assert sum(line.startswith("exit") for line in errors) == 1, errors
            log = (work / "log").read_text()
            assert "TerminalGlass" not in log and "Failed to load" not in log, log
        except BaseException:
            print((work / "log").read_text()[-3000:] if (work / "log").exists() else "")
            raise
        finally:
            for process in (shell, *terminals):
                if process and process.poll() is None:
                    process.terminate()
                    process.wait()
    print("PASS: terminals are glass while the wallpaper shows, and opaque otherwise")


if __name__ == "__main__":
    main()
