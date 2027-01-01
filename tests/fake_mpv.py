#!/usr/bin/env python3
"""mpv's playlist without the sound, for the music tests: in place of mpv.Mpv, or run like mpv."""

import asyncio
import itertools
import json
import sys


class FakeProcess:
    pid = 4242


class FakeMpv:
    def __init__(self, on_event, on_exit):
        self.on_event, self.on_exit = on_event, on_exit
        self.running = False
        self.process = FakeProcess()
        self.playlist = []  # {"id", "url", "options"}
        self.at = -1
        self.properties = {"pause": False, "loop-file": "no", "time-pos": 0.0, "volume": 100}
        self.broken = lambda url: None  # Called for each song to start, True if it does not play
        self.played = []
        self.ids = itertools.count(1)

    async def start(self, environment):
        self.running = True

    async def stop(self):
        self.running = False

    def urls(self):
        return [item["url"] for item in self.playlist]

    def _begin(self, at):
        self.at = at
        if not 0 <= at < len(self.playlist):
            self.at = -1
            self.playlist = [] if at < 0 else self.playlist
            self.on_event({"event": "property-change", "name": "idle-active", "data": True})
            return
        item = self.playlist[at]
        self.properties["time-pos"] = float(item["options"].get("start", 0))
        self.played.append(item["url"])
        self.on_event({"event": "start-file", "playlist_entry_id": item["id"]})
        if self.broken(item["url"]):
            self.finish("error")
        else:
            self.on_event({"event": "file-loaded"})
            self.on_event({"event": "playback-restart"})

    def finish(self, reason="eof"):
        """The song ends by itself."""
        item = self.playlist[self.at]
        self.on_event({"event": "end-file", "reason": reason, "playlist_entry_id": item["id"]})
        if reason == "eof" and self.properties["loop-file"] == "inf":
            raise AssertionError("A repeated song does not end")
        self._begin(self.at + 1 if self.at + 1 < len(self.playlist) else 10 ** 6)

    async def call(self, *command):
        if isinstance(command[0], dict):
            named = command[0]
            item = {"id": next(self.ids), "url": named["url"], "options": named["options"]}
            if named["flags"] == "replace":
                self.playlist = [item]
                self._begin(0)
            elif named["flags"] == "append":
                self.playlist.append(item)
            elif named["flags"] == "insert-at":
                self.playlist.insert(named["index"], item)
                self.at += named["index"] <= self.at
            return {"playlist_entry_id": item["id"]}
        name, *values = command
        if name == "get_property":
            if values[0] == "playlist-pos":
                return self.at
            if values[0] == "idle-active":
                return self.at < 0
            return self.properties[values[0]]
        if name == "set_property":
            changed = self.properties.get(values[0]) != values[1]
            self.properties[values[0]] = values[1]
            if values[0] == "pause" and changed:
                self.on_event({"event": "property-change", "name": "pause", "data": values[1]})
        elif name == "playlist-remove":
            assert values[0] != self.at, "The playing song must not be removed"
            del self.playlist[values[0]]
            self.at -= values[0] < self.at
        elif name == "playlist-play-index":
            self._begin(values[0])
        elif name == "seek":
            self.properties["time-pos"] = values[0]
        elif name == "stop":
            self.playlist = []
            self._begin(-1)
        else:
            raise AssertionError(name)


async def serve(path):
    clients = []

    def emit(event):
        for writer in clients:
            writer.write(json.dumps(event).encode() + b"\n")
    fake = FakeMpv(emit, None)
    done = asyncio.Event()

    async def client(reader, writer):
        clients.append(writer)
        while line := await reader.readline():
            request = json.loads(line)
            command = request["command"]
            if command == ["quit"]:
                done.set()
            data = None if command in (["quit"],) or "observe_property" in command else await fake.call(*([command] if isinstance(command, dict) else command))
            writer.write(json.dumps({"request_id": request["request_id"], "error": "success", "data": data}).encode() + b"\n")
    server = await asyncio.start_unix_server(client, path)
    await done.wait()
    server.close()


if __name__ == "__main__":
    asyncio.run(serve(next(argument.split("=", 1)[1] for argument in sys.argv if argument.startswith("--input-ipc-server="))))
