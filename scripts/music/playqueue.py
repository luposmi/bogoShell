"""The queue: one list of songs from anywhere, with shuffle, repeat and undo."""

import itertools
import random

REPEATS = ("off", "all", "one")


class Queue:
    def __init__(self, rng=None):
        self.entries = []  # {"uid", "track"}, in the order they play
        self.natural = []  # uids in their order without shuffle
        self.current = None  # uid
        self.shuffle = False
        self.repeat = "off"
        self.random = rng or random.Random()
        self._uids = itertools.count(1)

    def _new(self, tracks):
        return [{"uid": next(self._uids), "track": track} for track in tracks]

    def _shuffled(self, entries):
        entries = list(entries)
        self.random.shuffle(entries)
        return entries

    @property
    def index(self):
        return self.position_of(self.current)

    def position_of(self, uid):
        return next((i for i, entry in enumerate(self.entries) if entry["uid"] == uid), -1)

    def entry(self, uid=None):
        at = self.position_of(self.current if uid is None else uid)
        return self.entries[at] if at >= 0 else None

    def replace(self, tracks, start=None):
        """A new queue that plays from the song at start. Without one it plays from the top, or anywhere with shuffle."""
        entries = self._new(tracks)
        self.natural = [entry["uid"] for entry in entries]
        if not entries:
            self.entries, self.current = [], None
            return
        if self.shuffle:
            first = entries[start] if start is not None else self.random.choice(entries)
            self.entries = [first, *self._shuffled(entry for entry in entries if entry is not first)]
        else:
            self.entries = entries
            first = entries[start or 0]
        self.current = first["uid"]

    def insert_next(self, tracks):
        """Songs to play after the current one. Returns their entries."""
        entries = self._new(tracks)
        at = self.index + 1
        self.entries[at:at] = entries
        at = self.natural.index(self.current) + 1 if self.current in self.natural else 0
        self.natural[at:at] = [entry["uid"] for entry in entries]
        if self.current is None and entries:
            self.current = entries[0]["uid"]
        return entries

    def append(self, tracks):
        entries = self._new(tracks)
        self.entries += entries
        self.natural += [entry["uid"] for entry in entries]
        if self.current is None and entries:
            self.current = entries[0]["uid"]
        return entries

    def remove(self, uid):
        """Returns whether it was the current song. The one after it takes its place."""
        at = self.position_of(uid)
        if at < 0:
            return False
        was_current = uid == self.current
        del self.entries[at]
        self.natural.remove(uid)
        if was_current:
            self.current = self.entries[min(at, len(self.entries) - 1)]["uid"] if self.entries else None
        return was_current

    def clear_upcoming(self):
        keep = self.entries[:self.index + 1]
        self.entries = keep
        kept = {entry["uid"] for entry in keep}
        self.natural = [uid for uid in self.natural if uid in kept]

    def replace_upcoming(self, tracks):
        """Replaces everything after the current song, keeping what plays now untouched."""
        if self.current is None:
            self.replace(tracks, 0)
            return
        self.clear_upcoming()
        entries = self._new(tracks)
        self.natural += [entry["uid"] for entry in entries]
        self.entries += self._shuffled(entries) if self.shuffle else entries

    def move(self, uid, by):
        at = self.position_of(uid)
        to = max(0, min(len(self.entries) - 1, at + by))
        if at < 0 or to == at:
            return False
        self.entries.insert(to, self.entries.pop(at))
        if not self.shuffle:
            self.natural = [entry["uid"] for entry in self.entries]
        return True

    def set_shuffle(self, on):
        """Shuffles what is still to come. Without shuffle the songs go back to their places, around the current one."""
        if on == self.shuffle:
            return
        self.shuffle = on
        if on:
            at = self.index + 1
            self.entries[at:] = self._shuffled(self.entries[at:])
        else:
            places = {uid: i for i, uid in enumerate(self.natural)}
            self.entries.sort(key=lambda entry: places[entry["uid"]])

    def neighbour(self, step, playable=lambda entry: True):
        """The uid before (-1) or after (1) the current one that can be played, around the ends with repeat. May be
        the current one itself, None if there is none."""
        count, at = len(self.entries), self.index
        if at < 0:
            return None
        for distance in range(1, count + 1):
            to = at + step * distance
            if not 0 <= to < count:
                if self.repeat == "off":
                    return None
                to %= count
            if playable(self.entries[to]):
                return self.entries[to]["uid"]
        return None

    def snapshot(self):
        return {"entries": list(self.entries), "natural": list(self.natural), "current": self.current}

    def restore(self, snapshot):
        self.entries, self.current = list(snapshot["entries"]), snapshot["current"]
        self.natural = list(snapshot["natural"])
        if not self.shuffle:
            places = {uid: i for i, uid in enumerate(self.natural)}
            self.entries.sort(key=lambda entry: places[entry["uid"]])

    def dump(self):
        places = {uid: i for i, uid in enumerate(self.natural)}
        return {"tracks": [entry["track"] for entry in self.entries], "natural": [places[entry["uid"]] for entry in self.entries],
                "index": self.index, "shuffle": self.shuffle, "repeat": self.repeat}

    def load(self, saved):
        self.entries = self._new(saved.get("tracks") or [])
        places = saved.get("natural") or []
        if sorted(places) != list(range(len(self.entries))):
            places = range(len(self.entries))
        self.natural = [entry["uid"] for _, entry in sorted(zip(places, self.entries), key=lambda pair: pair[0])]
        index = saved.get("index", -1)
        self.current = self.entries[index]["uid"] if 0 <= index < len(self.entries) else None
        self.shuffle = bool(saved.get("shuffle"))
        self.repeat = saved["repeat"] if saved.get("repeat") in REPEATS else "off"
