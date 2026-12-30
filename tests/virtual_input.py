#!/usr/bin/env python3
"""Real pointer moves, clicks and key presses for the test session (nested.py pointer / click / key), as a small Wayland client.

    python3 tests/virtual_input.py pointer 900 610
    python3 tests/virtual_input.py click 900 610 [left|right|middle]
    python3 tests/virtual_input.py key ctrl+c shift+x a Escape

It types into the compositor of WAYLAND_DISPLAY: use it through nested.py, which sets the test session's.
"""

import os
import re
import socket
import struct
import subprocess
import sys
import tempfile
import time

BUTTONS = {"left": 0x110, "right": 0x111, "middle": 0x112}
MODIFIERS = {"shift": (42, 1), "ctrl": (29, 4), "alt": (56, 8), "super": (125, 64)}
KEYS = {"escape": 1, "backspace": 14, "tab": 15, "return": 28, "enter": 28, "space": 57, "slash": 53,
        "up": 103, "left": 105, "right": 106, "down": 108, "pageup": 104, "pagedown": 109}
for start, letters in ((2, "1234567890"), (16, "qwertyuiop"), (30, "asdfghjkl"), (44, "zxcvbnm")):
    KEYS.update({letter: start + offset for offset, letter in enumerate(letters)})


class Client:
    def __init__(self):
        display = os.environ["WAYLAND_DISPLAY"]
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.settimeout(5)
        self.socket.connect(display if display.startswith("/") else os.path.join(os.environ["XDG_RUNTIME_DIR"], display))
        self.last_id = 1
        self.buffer = b""
        self.globals = {}
        self.registry = self.new_id()
        self.send(1, 1, struct.pack("I", self.registry))
        self.roundtrip()

    def new_id(self):
        self.last_id += 1
        return self.last_id

    def send(self, target, opcode, payload=b"", descriptors=()):
        message = struct.pack("II", target, (len(payload) + 8) << 16 | opcode) + payload
        if descriptors:
            socket.send_fds(self.socket, [message], descriptors)
        else:
            self.socket.sendall(message)

    def roundtrip(self):
        callback = self.new_id()
        self.send(1, 0, struct.pack("I", callback))
        while True:
            while len(self.buffer) < 8 or len(self.buffer) < struct.unpack_from("I", self.buffer, 4)[0] >> 16:
                data = self.socket.recv(65536)
                if not data:
                    raise SystemExit("The compositor closed the connection")
                self.buffer += data
            target, header = struct.unpack_from("II", self.buffer)
            body, self.buffer = self.buffer[8:header >> 16], self.buffer[header >> 16:]
            opcode = header & 0xFFFF
            if target == 1 and opcode == 0:
                raise SystemExit(f"Wayland error: {body[12:]!r}")
            if target == self.registry and opcode == 0:
                name, length = struct.unpack_from("II", body)
                self.globals[body[8:8 + length - 1].decode()] = name
            if target == callback:
                return

    def bind(self, interface):
        if interface not in self.globals:
            raise SystemExit(f"The compositor has no {interface}")
        text = interface.encode() + b"\0"
        new = self.new_id()
        self.send(self.registry, 0, struct.pack("II", self.globals[interface], len(text))
                  + text.ljust((len(text) + 3) // 4 * 4, b"\0") + struct.pack("II", 1, new))
        return new


def now():
    return int(time.monotonic() * 1000) & 0xFFFFFFFF


def point(x, y, button=None):
    """Move the pointer there, and click if a button is given."""
    client = Client()
    manager = client.bind("zwlr_virtual_pointer_manager_v1")
    pointer = client.new_id()
    client.send(manager, 0, struct.pack("II", 0, pointer))
    width, height = map(int, re.search(r"(\d+)x(\d+)@", subprocess.check_output(["hyprctl", "monitors"], text=True)).groups())
    for step in (1, 0): # The first jump only enters what is there
        client.send(pointer, 1, struct.pack("IIIII", now(), x + step, y, width, height))
        client.send(pointer, 4)
        client.roundtrip()
        time.sleep(0.05)
    for state in (1, 0) if button else ():
        client.send(pointer, 2, struct.pack("III", now(), BUTTONS[button], state))
        client.send(pointer, 4)
        client.roundtrip()
        time.sleep(0.05)


def press(combinations):
    client = Client()
    seat = client.bind("wl_seat")
    manager = client.bind("zwp_virtual_keyboard_manager_v1")
    keyboard = client.new_id()
    client.send(manager, 0, struct.pack("II", seat, keyboard))
    keymap = subprocess.check_output(["xkbcli", "compile-keymap", "--layout", "us"]) + b"\0"
    with tempfile.TemporaryFile() as file:
        file.write(keymap)
        file.flush()
        client.send(keyboard, 0, struct.pack("II", 1, len(keymap)), [file.fileno()])
        client.roundtrip()
    time.sleep(0.1)
    for combination in combinations:
        *modifiers, key = combination.lower().split("+")
        mask = 0
        for modifier in modifiers:
            code, bit = MODIFIERS[modifier]
            mask |= bit
            client.send(keyboard, 1, struct.pack("III", now(), code, 1))
        client.send(keyboard, 2, struct.pack("IIII", mask, 0, 0, 0))
        for state in (1, 0):
            client.send(keyboard, 1, struct.pack("III", now(), KEYS[key], state))
            client.roundtrip()
            time.sleep(0.03)
        for modifier in modifiers:
            client.send(keyboard, 1, struct.pack("III", now(), MODIFIERS[modifier][0], 0))
        client.send(keyboard, 2, struct.pack("IIII", 0, 0, 0, 0))
        client.roundtrip()
        time.sleep(0.05)


if __name__ == "__main__":
    action, *arguments = sys.argv[1:] or ["help"]
    if action == "click" and len(arguments) in (2, 3):
        point(int(arguments[0]), int(arguments[1]), (arguments[2:] or ["left"])[0])
    elif action == "pointer" and len(arguments) == 2:
        point(int(arguments[0]), int(arguments[1]))
    elif action == "key" and arguments:
        press(arguments)
    else:
        raise SystemExit(__doc__)
