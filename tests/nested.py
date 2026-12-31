#!/usr/bin/env python3
"""Run this checkout of the shell in a separate, invisible Hyprland, to test without using the desktop.

    python3 tests/nested.py start                       # start it; edits to the checkout reload by themselves
    python3 tests/nested.py ipc launcher open           # like: qs -c ii ipc call launcher open
    python3 tests/nested.py shot out.png [x,y WxH]      # screenshot, optionally of a region
    python3 tests/nested.py pointer 900 610             # move its pointer
    python3 tests/nested.py click 900 610 [right]       # a real click there
    python3 tests/nested.py key ctrl+c shift+x Escape   # real key presses, to whatever has its keyboard
    python3 tests/nested.py run alacritty               # start a program in it, in the background
    python3 tests/nested.py exec hyprctl -j clients     # run a command in it and wait for it
    python3 tests/nested.py exec python3 tests/test_popup_menu_ui.py   # a UI test, without showing on the desktop
    python3 tests/nested.py log                         # the shell's log
    python3 tests/nested.py stop

It uses copies of the installed Hyprland config (without autostart and plugins), the shell's settings and the
current theme. Everything runs in a sandbox:
- The file system is read-only, but for a private folder that stop deletes.
- It has its own processes, so "killall qs" in it cannot reach the real shell.
- It has no input devices, sound, or real session bus. Of the system bus it can only read the state of
  battery, power profile, network and Bluetooth: Wi-Fi, brightness and so on cannot be changed.
- The internet is reachable.

Hyprland needs a parent display to start. Its window opens on a hidden special workspace and is gone as soon
as the virtual monitor exists. One instance at a time; a forgotten one ends after three hours.
"""

import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
HOME = Path.home()
RUNTIME = Path(f"/run/user/{os.getuid()}")
STATE = RUNTIME / "bogo-nested.json"
MONITOR = "TEST-1"
SIZE = "1920x1200"

READABLE_SERVICES = {
    "org.freedesktop.UPower": ["org.freedesktop.UPower.EnumerateDevices", "org.freedesktop.UPower.GetDisplayDevice",
                               "org.freedesktop.UPower.GetCriticalAction"],
    "org.freedesktop.UPower.PowerProfiles": [],
    "net.hadess.PowerProfiles": [],
    "org.bluez": [],
    "org.freedesktop.NetworkManager": ["org.freedesktop.NetworkManager.GetPermissions", "org.freedesktop.NetworkManager.GetDevices",
                                       "org.freedesktop.NetworkManager.Settings.ListConnections",
                                       "org.freedesktop.NetworkManager.Settings.Connection.GetSettings"],
}
READ_METHODS = ["org.freedesktop.DBus.Properties.Get", "org.freedesktop.DBus.Properties.GetAll",
                "org.freedesktop.DBus.ObjectManager.GetManagedObjects", "org.freedesktop.DBus.Introspectable.Introspect",
                "org.freedesktop.DBus.Peer.Ping"]


def wait_for(condition, what, seconds=15):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        result = condition()
        if result:
            return result
        time.sleep(0.1)
    raise RuntimeError(f"Timed out waiting for {what}")


# The desktop's own compositor

def parent_instance():
    instances = json.loads(subprocess.run(["hyprctl", "-j", "instances"], capture_output=True, text=True, check=True,
                                          env=dict(os.environ, XDG_RUNTIME_DIR=str(RUNTIME))).stdout)
    if len(instances) != 1:
        raise SystemExit(f"Expected one running Hyprland, found {len(instances)}.")
    return instances[0]


def parent_repl(parent, code):
    result = subprocess.run(["hyprctl", "repl", code], capture_output=True, text=True,
                            env=dict(os.environ, XDG_RUNTIME_DIR=str(RUNTIME), HYPRLAND_INSTANCE_SIGNATURE=parent["instance"]))
    if result.returncode != 0 or result.stdout.startswith("error"):
        raise RuntimeError(result.stdout + result.stderr)


# The nested one

def belongs(pid, work):
    """Whether pid is still the process this script started, not another one with a reused number."""
    try:
        return work.encode() in Path(f"/proc/{pid}/cmdline").read_bytes()
    except OSError:
        return False


def load():
    try:
        state = json.loads(STATE.read_text())
    except FileNotFoundError:
        return None
    return state if belongs(state["sandbox"], state["work"]) else None


def running():
    return load() or sys.exit("Not running: python3 tests/nested.py start")


def inside(state, command, **options):
    """Run a command in the sandbox, with the environment of the nested session."""
    environment = [f"{key}={value}" for key, value in state["environment"].items()]
    return subprocess.run(["nsenter", "--preserve-credentials", "-U", "-m", "-p", "-t", str(state["init"]), f"--wdns={ROOT}",
                           "env", "-u", "DISPLAY", *environment, *command], **options)


def output_of(state, command):
    return inside(state, command, capture_output=True, text=True).stdout


def prepare(work):
    """Copies of the settings, so that the session looks real and cannot change the originals."""
    for name in ("config/quickshell", "config/illogical-impulse", "cache", "state/quickshell/user", "data", "run"):
        (work / name).mkdir(parents=True)
    (work / "run").chmod(0o700)
    (work / "config/quickshell/ii").symlink_to(ROOT)
    for source, target in ((HOME / ".config/illogical-impulse/config.json", "config/illogical-impulse/config.json"),
                           (HOME / ".local/state/quickshell/states.json", "state/quickshell/states.json")):
        if source.exists():
            shutil.copy(source, work / target)
    theme = HOME / ".local/state/quickshell/user/generated"
    if theme.exists():
        shutil.copytree(theme, work / "state/quickshell/user/generated")
    (work / "state/quickshell/user/first_run.txt").touch()

    hypr = work / "config/hypr"
    shutil.copytree(HOME / ".config/hypr", hypr, ignore=shutil.ignore_patterns("plugins"))
    (hypr / "conf/autostart.lua").write_text("-- Nothing starts by itself in the test session\n")
    with (hypr / "hyprland.lua").open("a") as config:
        config.write(f'\nhl.monitor({{ output = "{MONITOR}", mode = "{SIZE}@60", position = "0x0", scale = 1 }})\n'
                     "hl.config({ misc = { disable_hyprland_logo = true, disable_splash_rendering = true } })\n")


def start_bus_proxy(work):
    rules = []
    for service, methods in READABLE_SERVICES.items():
        rules += [f"--see={service}", f"--broadcast={service}=*@/*"]
        rules += [f"--call={service}={method}@/*" for method in READ_METHODS + methods]
    proxy = subprocess.Popen(["timeout", "3h", "xdg-dbus-proxy", "unix:path=/run/dbus/system_bus_socket", str(work / "system-bus"),
                              "--filter", *rules], start_new_session=True, stdin=subprocess.DEVNULL,
                             stdout=(work / "proxy.log").open("w"), stderr=subprocess.STDOUT)
    wait_for((work / "system-bus").exists, "the system bus proxy")
    return proxy.pid


def start():
    if load():
        raise SystemExit("Already running: python3 tests/nested.py stop")
    for tool in ("bwrap", "xdg-dbus-proxy", "nsenter", "grim"):
        if not shutil.which(tool):
            raise SystemExit(f"{tool} is needed.")
    parent = parent_instance()
    work = Path(tempfile.mkdtemp(prefix="bogo-", dir="/tmp"))
    state = {"work": str(work), "sandbox": 0, "proxy": 0}
    try:
        prepare(work)
        state["proxy"] = start_bus_proxy(work)
        (work / "parent-display").touch()
        environment = {"XDG_RUNTIME_DIR": work / "run", "XDG_CONFIG_HOME": work / "config", "XDG_CACHE_HOME": work / "cache",
                       "XDG_STATE_HOME": work / "state", "XDG_DATA_HOME": work / "data"}
        environment = {key: str(value) for key, value in environment.items()}
        first = dict(environment, WAYLAND_DISPLAY=str(work / "parent-display"), XDG_BACKEND=str(work / "parent-display"),
                     AQ_DRM_DEVICES="/dev/null", HYPRLAND_NO_SD_VARS="1", HYPRLAND_NO_SD_TARGET="1", HYPRLAND_NO_SD_NOTIFY="1")
        command = ["timeout", "3h", "bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--dev-bind", "/dev/dri", "/dev/dri",
                   "--unshare-pid", "--die-with-parent", "--proc", "/proc", "--tmpfs", "/tmp", "--tmpfs", str(RUNTIME),
                   "--bind", str(work), str(work), "--ro-bind", str(ROOT), str(ROOT),
                   "--ro-bind", str(RUNTIME / parent["wl_socket"]), str(work / "parent-display"),
                   "--ro-bind", str(work / "system-bus"), "/run/dbus/system_bus_socket", "--chdir", "/",
                   "--info-fd", "1"]
        for name in ("HYPRLAND_INSTANCE_SIGNATURE", "DISPLAY", "DBUS_SESSION_BUS_ADDRESS"):
            command += ["--unsetenv", name]
        for key, value in first.items():
            command += ["--setenv", key, value]
        parent_repl(parent, 'bogoNestedRule = hl.window_rule({ name = "bogo-nested", match = { class = "^(aquamarine|Hyprland)$" }, '
                            'workspace = "special:nested silent", float = true, no_focus = true })')
        try:
            with (work / "info.json").open("w") as info, (work / "compositor.log").open("w") as log:
                # The bus does not know the desktop's display: what it starts by itself, such as a notification
                # daemon while no shell runs, would show its windows there
                sandbox = subprocess.Popen([*command, "sh", "-c", 'exec env -u WAYLAND_DISPLAY dbus-run-session -- sh -c \'echo "$DBUS_SESSION_BUS_ADDRESS" > "$1/session-bus"; '
                                            'exec env WAYLAND_DISPLAY="$1/parent-display" Hyprland -c "$1/config/hypr/hyprland.lua" >&2\' sh "$1"', "sh", str(work)],
                                           start_new_session=True, stdin=subprocess.DEVNULL, stdout=info, stderr=log)
            state["sandbox"] = sandbox.pid

            def socket():
                if sandbox.poll() is not None:
                    raise RuntimeError("Hyprland ended:\n" + (work / "compositor.log").read_text()[-3000:])
                return next((work / "run/hypr").glob("*/.socket.sock"), None) and next(work.glob("run/wayland-?"), None)

            display = wait_for(socket, "the nested Hyprland")
            state["init"] = json.loads((work / "info.json").read_text())["child-pid"]
            state["environment"] = dict(environment, WAYLAND_DISPLAY=display.name,
                                        HYPRLAND_INSTANCE_SIGNATURE=next((work / "run/hypr").glob("*/.socket.sock")).parent.name,
                                        DBUS_SESSION_BUS_ADDRESS=(work / "session-bus").read_text().strip())
            STATE.write_text(json.dumps(state))
            STATE.chmod(0o600)

            def monitors():
                return [monitor["name"] for monitor in json.loads(output_of(state, ["hyprctl", "-j", "monitors"]) or "[]")]

            window = wait_for(monitors, "its first monitor")
            inside(state, ["hyprctl", "output", "create", "headless", MONITOR], stdout=subprocess.DEVNULL)
            wait_for(lambda: MONITOR in monitors(), "the virtual monitor")
            for name in window: # The window on the desktop
                inside(state, ["hyprctl", "output", "remove", name], stdout=subprocess.DEVNULL)
            wait_for(lambda: monitors() == [MONITOR], "its window to close")
        finally:
            parent_repl(parent, "if bogoNestedRule then bogoNestedRule:set_enabled(false); bogoNestedRule = nil end")
        background(state, ["hyprpaper"], "hyprpaper.log")
        background(state, ["qs", "-c", "ii", "--no-color"], "shell.log")
        wait_for(lambda: "Configuration Loaded" in log_text(state) or "Failed to load" in log_text(state), "the shell")
    except BaseException:
        end(state)
        raise
    inside(state, ["hyprctl", "dismissnotify"], stdout=subprocess.DEVNULL) # About start-hyprland
    errors = [line for line in log_text(state).splitlines() if "Failed to load" in line or "caused by" in line]
    config_errors = output_of(state, ["hyprctl", "configerrors"]).strip()
    print("\n".join(errors) or f"Running: {MONITOR} {SIZE}, files in {work}")
    if config_errors:
        print("Hyprland config errors:", config_errors)


def log_text(state):
    try:
        return (Path(state["work"]) / "shell.log").read_text(errors="replace")
    except FileNotFoundError:
        return ""


def background(state, command, log="run.log"):
    inside(state, ["sh", "-c", 'log=$1; shift; setsid "$@" >> "$log" 2>&1 < /dev/null &', "sh", f"{state['work']}/{log}", *command])


def end(state):
    work = Path(state["work"])
    for pid in (state["sandbox"], state["proxy"]):
        if pid and belongs(pid, str(work)):
            os.killpg(pid, signal.SIGTERM) # Started as the leader of its own process group
            try:
                wait_for(lambda: not belongs(pid, str(work)), "the sandbox to end", 5)
            except RuntimeError:
                os.killpg(pid, signal.SIGKILL)
    if state.get("init"): # The sandbox's first process: everything in it ends with it
        try:
            wait_for(lambda: not belongs(state["init"], str(work)), "the sandbox to end", 3)
        except RuntimeError:
            if belongs(state["init"], str(work)):
                os.kill(state["init"], signal.SIGKILL)
    if work.name.startswith("bogo-") and work.parent == Path("/tmp") and not work.is_symlink():
        shutil.rmtree(work, ignore_errors=True) # Does not follow the link to the checkout
    STATE.unlink(missing_ok=True)


def main():
    action, *arguments = sys.argv[1:] or ["help"]
    if action == "start":
        start()
    elif action == "stop":
        end(running())
    elif action == "ipc":
        sys.exit(inside(running(), ["qs", "-c", "ii", "ipc", "call", *arguments]).returncode)
    elif action == "shot" and arguments:
        region = ["-g", " ".join(arguments[1:])] if len(arguments) > 1 else []
        state = running()
        with open(arguments[0], "wb") as target:
            sys.exit(inside(state, ["grim", *(region or ["-o", MONITOR]), "-"], stdout=target).returncode)
    elif action in ("pointer", "click", "key") and arguments:
        sys.exit(inside(running(), ["python3", str(ROOT / "tests/virtual_input.py"), action, *arguments]).returncode)
    elif action == "run" and arguments:
        background(running(), arguments)
    elif action == "exec" and arguments:
        sys.exit(inside(running(), arguments).returncode)
    elif action == "log":
        print(log_text(running()), end="")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
