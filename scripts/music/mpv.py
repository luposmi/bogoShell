"""One mpv in the background, controlled over its JSON IPC socket."""

import asyncio
import itertools
import json
import os
from pathlib import Path

HERE = Path(__file__).resolve().parent
MPRIS = ("/usr/lib/mpv-mpris/mpris.so", "/etc/mpv/scripts/mpris.so", "/usr/share/mpv/scripts/mpris.so")


class MpvError(Exception):
    pass


def mpris_plugin():
    paths = [os.environ["MUSICD_MPRIS"]] if "MUSICD_MPRIS" in os.environ else MPRIS
    return next((path for path in paths if path and Path(path).exists()), None)


def arguments(socket):
    """mpv without the user's settings, and with a yt-dlp that never uses cookies."""
    plugin = mpris_plugin()
    return [
        os.environ.get("MUSICD_MPV", "mpv"), "--no-config", "--idle=yes", "--no-video", "--no-terminal",
        "--audio-display=no", "--audio-client-name=Music", f"--input-ipc-server={socket}",
        "--gapless-audio=weak", "--prefetch-playlist=yes",
        "--replaygain=track", "--af=lavfi=[loudnorm=I=-16:TP=-1.5:LRA=11]",
        "--demuxer-lavf-o=probesize=32768,analyzeduration=500000",
        "--cookies=no", "--ytdl=yes", "--ytdl-format=bestaudio/best",
        # ytdlp.py sees to this by itself; here it also holds should mpv ever find another yt-dlp
        "--ytdl-raw-options=ignore-config=,no-cookies=,no-cookies-from-browser=",
        "--script-opts-append=ytdl_hook-try_ytdl_first=yes",
        "--script-opts-append=ytdl_hook-all_formats=no",
        f"--script-opts-append=ytdl_hook-ytdl_path={HERE / 'ytdlp.py'}",
        *([f"--script={plugin}"] if plugin else []),
        *os.environ.get("MUSICD_MPV_ARGS", "").split(),
    ]


class Mpv:
    def __init__(self, socket, on_event, on_exit):
        self.socket = Path(socket)
        self.on_event = on_event
        self.on_exit = on_exit
        self.process = None
        self._writer = None
        self._ids = itertools.count(1)
        self._waiting = {}

    @property
    def running(self):
        return self._writer is not None

    async def start(self, environment):
        if self.running:
            return
        self.socket.unlink(missing_ok=True)
        self.process = await asyncio.create_subprocess_exec(
            *arguments(self.socket), stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.DEVNULL,
            env={**os.environ, **environment})
        for _ in range(200):
            try:
                reader, self._writer = await asyncio.open_unix_connection(self.socket, limit=8 * 1024 * 1024)
                break
            except OSError:
                if self.process.returncode is not None:
                    raise MpvError("mpv did not start")
                await asyncio.sleep(0.03)
        else:
            self.process.kill()
            raise MpvError("mpv does not answer")
        asyncio.ensure_future(self._read(reader))
        for i, name in enumerate(("pause", "duration", "idle-active", "volume"), 1):
            await self.call("observe_property", i, name)

    async def _read(self, reader):
        try:
            while line := await reader.readline():
                message = json.loads(line)
                if "event" in message:
                    self.on_event(message)
                elif (waiting := self._waiting.pop(message.get("request_id"), None)) and not waiting.done():
                    if message.get("error") == "success":
                        waiting.set_result(message.get("data"))
                    else:
                        waiting.set_exception(MpvError(message.get("error")))
        except (OSError, ValueError) as error:
            print("mpv:", error, flush=True)
        finally:
            self._writer.close()
            self._writer = None
            for waiting in self._waiting.values():
                if not waiting.done():
                    waiting.set_exception(MpvError("mpv has ended"))
            self._waiting.clear()
            await self.process.wait()
            self.on_exit()

    async def call(self, *command):
        """A command with positional arguments, or one dictionary with named ones."""
        if not self.running:
            raise MpvError("mpv is not running")
        request = next(self._ids)
        waiting = self._waiting[request] = asyncio.get_running_loop().create_future()
        value = command[0] if isinstance(command[0], dict) else list(command)
        self._writer.write(json.dumps({"command": value, "request_id": request}).encode() + b"\n")
        try:
            return await asyncio.wait_for(waiting, 10)
        except asyncio.TimeoutError:
            self._waiting.pop(request, None)
            raise MpvError("mpv does not answer") from None

    async def stop(self):
        if not self.running:
            return
        try:
            await self.call("quit")
        except MpvError:
            pass
        try:
            await asyncio.wait_for(self.process.wait(), 3)
        except asyncio.TimeoutError:
            self.process.kill()
