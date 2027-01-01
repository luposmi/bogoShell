"""Leaves YouTube alone for a while after it asked whether we are a bot. Shared by the daemon and ytdlp.py."""

import json
import os
from pathlib import Path
import re
import time

MINUTES = (1, 2, 5, 15, 60)
# Not "Sign in to confirm your age", which is about one video
REFUSED = re.compile(r"confirm you.{1,3}re not a bot|HTTP Error 429|\b429\b.*Too Many Requests|Too Many Requests"
                     r"|rate.?limited by YouTube|content isn.t available, try again later", re.I)


class Backoff:
    def __init__(self, path, clock=time.time):
        self.path = Path(path)
        self.clock = clock

    def read(self):
        try:
            record = json.loads(self.path.read_text())
            return {"until": float(record["until"]), "strikes": int(record["strikes"])}
        except (OSError, ValueError, KeyError, TypeError):
            return {"until": 0.0, "strikes": 0}

    def until(self):
        """When YouTube may be asked again, 0 if now."""
        until = self.read()["until"]
        # A clock that was wrong must not block for days
        return until if 0 < until - self.clock() <= MINUTES[-1] * 60 else 0

    def refused(self, text):
        return bool(REFUSED.search(text or ""))

    def strike(self):
        if self.until():  # Another request of the same moment
            return
        strikes = self.read()["strikes"]
        wait = MINUTES[min(strikes, len(MINUTES) - 1)] * 60
        temporary = self.path.with_name(f".{self.path.name}.{os.getpid()}")
        temporary.write_text(json.dumps({"until": self.clock() + wait, "strikes": strikes + 1}))
        temporary.replace(self.path)

    def worked(self):
        if not self.until():
            self.path.unlink(missing_ok=True)
