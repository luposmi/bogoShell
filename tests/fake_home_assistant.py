#!/usr/bin/env python3
"""A tiny Home Assistant WebSocket API stand-in for tests (standard library only).

Usage: fake_home_assistant.py PORT LOG_FILE
Speaks the parts of the protocol the shell uses: auth, subscribe_entities (compact a/c events),
call_service for light.turn_on/turn_off, and ping. Every received message is appended to LOG_FILE.
"""

import base64
import hashlib
import json
import socket
import struct
import sys
import threading
import time

TOKEN = "test-token"
LIGHTS = {
    "light.bedroom_lights": {"s": "off", "a": {"friendly_name": "Bedroom lights", "supported_color_modes": ["onoff"]}},
    "light.bed_dimmable_light": {"s": "on", "a": {"friendly_name": "Bed light", "brightness": 128, "supported_color_modes": ["brightness"]}},
    "light.kitchen_dimmable_light": {"s": "unavailable", "a": {"friendly_name": "Kitchen light", "supported_color_modes": ["color_temp"]}},
    "light.slow_light": {"s": "on", "a": {"friendly_name": "Slow light", "brightness": 25, "supported_color_modes": ["brightness"]}},
    # A group reports in-between values while its members follow, and an average at the end
    "light.test_group": {"s": "on", "a": {"friendly_name": "Group", "brightness": 50, "supported_color_modes": ["brightness"],
                                          "group_entities": ["light.member_a", "light.member_b"]}},
}


def read_exact(conn, size):
    data = b""
    while len(data) < size:
        chunk = conn.recv(size - len(data))
        if not chunk:
            raise ConnectionError
        data += chunk
    return data


def read_frame(conn):
    first, second = read_exact(conn, 2)
    opcode = first & 0x0F
    length = second & 0x7F
    if length == 126:
        length = struct.unpack(">H", read_exact(conn, 2))[0]
    elif length == 127:
        length = struct.unpack(">Q", read_exact(conn, 8))[0]
    mask = read_exact(conn, 4) if second & 0x80 else b"\0\0\0\0"
    payload = bytes(b ^ mask[i % 4] for i, b in enumerate(read_exact(conn, length)))
    return opcode, payload


def send_text(conn, text):
    payload = text.encode()
    header = bytes([0x81])
    if len(payload) < 126:
        header += bytes([len(payload)])
    elif len(payload) < 65536:
        header += bytes([126]) + struct.pack(">H", len(payload))
    else:
        header += bytes([127]) + struct.pack(">Q", len(payload))
    conn.sendall(header + payload)


def serve(conn, log_path):
    request = b""
    while b"\r\n\r\n" not in request:
        request += conn.recv(4096)
    key = next(line.split(":", 1)[1].strip() for line in request.decode().split("\r\n")
               if line.lower().startswith("sec-websocket-key:"))
    accept = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
    conn.sendall(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                  f"Sec-WebSocket-Accept: {accept}\r\n\r\n").encode())
    send = lambda message: send_text(conn, json.dumps(message))
    send({"type": "auth_required", "ha_version": "2026.12.0"})
    subscription = None
    while True:
        opcode, payload = read_frame(conn)
        if opcode == 8:
            return
        if opcode != 1:
            continue
        message = json.loads(payload)
        with open(log_path, "a") as log:
            log.write(json.dumps(message) + "\n")
        kind = message.get("type")
        if kind == "auth":
            send({"type": "auth_ok"} if message.get("access_token") == TOKEN else {"type": "auth_invalid", "message": "Invalid access token"})
        elif kind == "subscribe_entities":
            subscription = message["id"]
            send({"id": subscription, "type": "result", "success": True, "result": None})
            wanted = message.get("entity_ids") or list(LIGHTS)
            send({"id": subscription, "type": "event", "event": {"a": {e: LIGHTS[e] for e in wanted if e in LIGHTS}}})
        elif kind == "call_service":
            send({"id": message["id"], "type": "result", "success": True, "result": {"context": {}}})
            entity = message["target"]["entity_id"]
            light = LIGHTS[entity]
            if message["service"] == "turn_off":
                change = {"+": {"s": "off"}, "-": {"a": ["brightness"]}}
                light["s"] = "off"
            else:
                percent = message.get("service_data", {}).get("brightness_pct")
                brightness = round(percent * 255 / 100) if percent else light["a"].get("brightness", 255)
                change = {"+": {"s": "on", "a": {"brightness": brightness}}}
                light["s"] = "on"
                light["a"]["brightness"] = brightness  # a plain turn_on comes back at this level
            if subscription is not None and "group_entities" in light["a"] and "brightness" in change["+"].get("a", {}):
                final = change["+"]["a"]["brightness"]
                send({"id": subscription, "type": "event", "event": {"c": {entity: {"+": {"s": "on", "a": {"brightness": 13}}}}}})
                time.sleep(0.3)
                send({"id": subscription, "type": "event", "event": {"c": {entity: {"+": {"s": "on", "a": {"brightness": round(final * 0.9)}}}}}})
            elif subscription is not None:
                send({"id": subscription, "type": "event", "event": {"c": {entity: change}}})
        elif kind == "ping":
            send({"id": message["id"], "type": "pong"})


def main():
    port, log_path = int(sys.argv[1]), sys.argv[2]
    server = socket.socket()
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(("127.0.0.1", port))
    server.listen()
    print("ready", flush=True)
    while True:
        conn, _ = server.accept()
        threading.Thread(target=lambda: _safe(conn, log_path), daemon=True).start()


def _safe(conn, log_path):
    try:
        serve(conn, log_path)
    except (ConnectionError, OSError):
        pass
    finally:
        conn.close()


if __name__ == "__main__":
    main()
