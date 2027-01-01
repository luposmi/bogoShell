"""Plays the queue with mpv.

mpv only knows the song before, the current one and the next one. That is enough for it to prepare the next song, and for
the media keys (MPRIS) to go back and forth by themselves; whenever it moves on, its list is moved along."""

import asyncio

from mpv import MpvError
from playqueue import REPEATS

GIVE_UP = 3  # Songs in a row that did not play


class Player:
    def __init__(self, queue, library, backoff, mpv_factory, environment, changed, notify, cache=None, on_cached=None, on_sleep_fired=None):
        self.queue = queue
        self.library = library
        self.backoff = backoff
        self.environment = environment
        self.changed = changed  # Called with "state", "queue" or "position"
        self.notify = notify  # Called with a text for the user
        self.cache = cache
        self.on_cached = on_cached
        self.on_sleep_fired = on_sleep_fired
        self._recordings = {}  # playlist_entry_id -> (track, staging Path)
        self._cache_tasks = set()
        self.events = asyncio.Queue()
        self.mpv = mpv_factory(self.events.put_nowait, lambda: self.events.put_nowait({"event": "exit"}))
        # One thing at a time, so that an event never meets half a change
        self.lock = asyncio.Lock()
        self.mirror = []  # mpv's list: [its id, uid, whether it starts in the middle]
        self.active = False  # mpv has a song
        self.loaded = False  # …and it is ready
        self.paused = True
        self.position = 0.0
        self.duration = 0.0
        self.volume = 100
        self.sleep_after_song = False
        self.failures = 0
        self.first_failed = None
        self.resume = None  # (uid, position) of a stream that broke off
        self.resumed = None
        self.undo_steps = []

    @property
    def playing(self):
        return self.active and not self.paused

    @property
    def loading(self):
        return self.active and not self.loaded

    def file_of(self, track):
        """The file to play for a song (local ~/Music copy or cached online track), None if streaming."""
        copy = self.library.tracks.get(track["id"]) if track["source"] == "local" else self.library.copy_of(track)
        if copy:
            return copy["path"]
        if track.get("path"):
            return track["path"]
        if self.cache and track.get("video"):
            return self.cache.path_of(track["video"])
        return None

    def playable(self, entry):
        return bool(self.file_of(entry["track"])) or not self.backoff.until()

    def url_of(self, track):
        return self.file_of(track) or f"https://www.youtube.com/watch?v={track['video']}"

    async def watch(self):
        """Handles what mpv reports, for ever."""
        while True:
            event = await self.events.get()
            async with self.lock:
                try:
                    await self._handle(event)
                except Exception as error:  # One odd event must not leave mpv unattended
                    print(f"player: {type(error).__name__}: {error} at {event}", flush=True)

    async def tick(self):
        """Asks for the position once a second."""
        while True:
            await asyncio.sleep(1)
            if self.playing and self.loaded:
                await self._read_position()

    async def _read_position(self):
        try:
            position = await self.mpv.call("get_property", "time-pos")
        except MpvError:
            return
        if self.loaded and position is not None:
            self.position = max(0.0, position)
            self.changed("position")

    # What mpv does

    async def _add(self, uid, flags, at=-1, position=0):
        track = self.queue.entry(uid)["track"]
        options = {"force-media-title": track["title"]}
        if position:
            options["start"] = str(position)
        local_file = self.file_of(track)
        staging = None
        if local_file:
            if self.cache and track["source"] != "local" and track.get("video") and not self.library.copy_of(track):
                self.cache.path_of(track["video"], touch=True)
        elif self.cache and position == 0 and track.get("video"):
            staging = self.cache.staging_path(track["video"])
            options["stream-record"] = str(staging)
        url = local_file or f"https://www.youtube.com/watch?v={track['video']}"
        answer = await self.mpv.call({"name": "loadfile", "url": url, "flags": flags, "index": at, "options": options})
        if staging is not None:
            self._recordings[answer["playlist_entry_id"]] = (track, staging)
        return [answer["playlist_entry_id"], uid, bool(position)]

    async def _load(self, uid, position=0):
        was_running = self.mpv.running
        await self.mpv.start(self.environment)
        if not was_running:
            await self.mpv.call("set_property", "volume", self.volume)
        self.queue.current = uid
        self.position = position
        self.duration = self.queue.entry(uid)["track"]["duration"]
        known = next((i for i, item in enumerate(self.mirror) if item[1] == uid and not item[2]), None)
        self.loaded = False
        if known is not None and self.active and not position:
            await self.mpv.call("playlist-play-index", known)
        else:
            self.mirror = [await self._add(uid, "replace", position=position)]
        self.active = True
        self.paused = False
        await self.mpv.call("set_property", "pause", False)
        self.changed("queue")
        self.changed("state")
        await self._follow()

    async def _follow(self):
        """Makes mpv's list the songs around the current one."""
        if not self.active:
            return
        at = next((i for i, item in enumerate(self.mirror) if item[1] == self.queue.current), None)
        if at is None:
            return
        previous = self.queue.neighbour(-1, self.playable)
        following = None if self.sleep_after_song else self.queue.neighbour(1, self.playable)
        alone = following == self.queue.current
        wanted = [[] if alone or uid is None else [uid] for uid in (previous, following)]
        # From the end, so that the places before stay the same
        for start, end, uids in ((at + 1, len(self.mirror), wanted[1]), (0, at, wanted[0])):
            if [item[1] for item in self.mirror[start:end] if not item[2]] == uids and end - start == len(uids):
                continue
            for place in range(end - 1, start - 1, -1):
                await self.mpv.call("playlist-remove", place)
                del self.mirror[place]
            for uid in uids:
                item = await self._add(uid, "insert-at" if start < len(self.mirror) else "append", start)
                self.mirror.insert(start, item)
        repeat = False if self.sleep_after_song else (self.queue.repeat == "one" or (alone and self.queue.repeat == "all"))
        await self.mpv.call("set_property", "loop-file", "inf" if repeat else "no")

    async def _halt(self, position=0):
        """Nothing plays any more. The current song stays, to go on from there."""
        was_active, self.active, self.loaded, self.paused = self.active, False, False, True
        self.position, self.mirror = position, []
        if was_active and self.mpv.running:
            await self.mpv.call("stop")
        self.changed("state")

    async def _handle(self, event):
        kind = event["event"]
        if kind == "exit":
            self.active = self.loaded = False
            self.paused, self.mirror = True, []
            for _, staging in self._recordings.values():
                staging.unlink(missing_ok=True)
            self._recordings.clear()
            self.changed("state")
        elif kind == "start-file":
            await self._started(event["playlist_entry_id"])
        elif kind == "file-loaded":
            self.loaded = True
            self.failures, self.first_failed = 0, None
            if self.resumed != self.queue.current:
                self.resumed = None
            await self.mpv.call("set_property", "start", "none")  # Or repeating it would start in the middle again
            self.changed("state")
        elif kind == "playback-restart":
            await self._read_position()
        elif kind == "property-change":
            await self._property(event["name"], event.get("data"))
        elif kind == "end-file":
            self._ended(event)

    async def _started(self, entry):
        place = await self.mpv.call("get_property", "playlist-pos")
        if not 0 <= place < len(self.mirror) or self.mirror[place][0] != entry:
            return  # It has moved on since
        if self.failures >= GIVE_UP:
            return await self._give_up("Three songs in a row did not play. Is there a connection?")
        uid = self.mirror[place][1]
        if self.resume:
            (uid, position), self.resume = self.resume, None
            self.resumed = uid
            if self.queue.entry(uid):
                return await self._load(uid, position)
            return
        self.active, self.loaded = True, False
        if uid != self.queue.current:
            self.queue.current = uid
            self.position = 0.0
            self.duration = self.queue.entry(uid)["track"]["duration"]
            self.changed("queue")
        self.changed("state")
        await self._follow()

    def _ended(self, event):
        entry_id = event.get("playlist_entry_id")
        recorded = self._recordings.pop(entry_id, None)
        item = next((item for item in self.mirror if item[0] == entry_id), None)
        entry = self.queue.entry(item[1]) if item else None
        reason = event.get("reason")
        broke_off = bool(entry) and self.loaded and not self.file_of(entry["track"]) and 0 < self.position < self.duration - 15
        if recorded:
            rec_track, staging = recorded
            if self.cache and reason in ("eof", "stop") and not broke_off:
                current_entry = self.queue.entry()
                keep = current_entry["track"].get("video", "") if current_entry else ""
                task = asyncio.ensure_future(self._commit_recording(rec_track, staging, reason == "eof", keep))
                self._cache_tasks.add(task)
                task.add_done_callback(self._cache_tasks.discard)
            else:
                staging.unlink(missing_ok=True)
        if not entry or reason not in ("eof", "error"):
            return
        self.loaded = False
        if broke_off and self.resumed != item[1]:  # The address of a stream only works for some hours
            self.resume = (item[1], self.position)
        elif reason == "error":
            if self.first_failed is None:
                self.first_failed = item[1]
            if self.backoff.until():
                self.notify("YouTube wants a pause. Songs on this computer still play.")
            else:
                self.failures += 1
                self.notify(f"“{entry['track']['title']}” could not be played")

    async def _commit_recording(self, track, staging, played_to_eof, keep_video):
        if await self.cache.commit(track, staging, played_to_eof=played_to_eof, keep_video=keep_video):
            if self.on_cached:
                self.on_cached()

    async def _property(self, name, value):
        if name == "pause" and self.active:
            self.paused = bool(value)
            self.changed("state")
        elif name == "duration" and value and self.active:
            self.duration = value
            self.changed("state")
        elif name == "volume" and value is not None:
            level = max(0, min(100, round(float(value))))
            if level != self.volume:
                self.volume = level
                self.changed("state")
        elif name == "idle-active" and value and self.active:
            if not await self.mpv.call("get_property", "idle-active"):
                return  # It plays again already
            if self.resume:
                (uid, position), self.resume = self.resume, None
                self.resumed = uid
                if self.queue.entry(uid):
                    return await self._load(uid, position)
            if self.sleep_after_song:
                self.sleep_after_song = False
                if self.on_sleep_fired:
                    self.on_sleep_fired()
                following = self.queue.neighbour(1, self.playable)
                if following and following != self.queue.current:
                    self.queue.current = following
                    self.duration = self.queue.entry(following)["track"]["duration"]
                    self.changed("queue")
                await self._halt()
                self.notify("Sleep timer paused playback")
                return
            following = self.queue.neighbour(1, self.playable)
            if following and self.failures < GIVE_UP:
                return await self._load(following)
            if self.first_failed:
                return await self._give_up()
            if self.queue.neighbour(1):
                self.notify("YouTube wants a pause. Songs on this computer still play.")
            await self._halt()

    async def _give_up(self, text=""):
        if text:
            self.notify(text)
        if self.queue.entry(self.first_failed):
            self.queue.current = self.first_failed
            self.changed("queue")
        self.failures, self.first_failed = 0, None
        await self._halt()

    # What the user does. Each holds the lock.

    def remember(self):
        self.undo_steps = [*self.undo_steps[-9:], ("queue", {**self.queue.snapshot(), "position": self.position, "playing": self.playing})]

    async def play(self, uid):
        async with self.lock:
            entry = self.queue.entry(uid)
            if not entry:
                return
            self.failures, self.first_failed, self.resumed = 0, None, None
            if not self.playable(entry):
                self.notify("YouTube wants a pause. Songs on this computer still play.")
                return
            if uid == self.queue.current and self.active:
                await self.mpv.call("set_property", "pause", False)
            else:
                await self._load(uid, self.position if uid == self.queue.current else 0)

    async def replace(self, tracks, start):
        async with self.lock:
            self.remember()
            self.queue.replace(tracks, start)
            self.changed("queue")
            await self._restart(True)

    async def _restart(self, play, position=0):
        """After the current song became another one."""
        self.failures, self.first_failed, self.resumed = 0, None, None
        entry = self.queue.entry()
        if entry and play and not self.playable(entry):
            self.notify("YouTube wants a pause. Songs on this computer still play.")
            play = False
        if entry and play:
            await self._load(entry["uid"], position)
        else:
            self.duration = entry["track"]["duration"] if entry else 0
            await self._halt(position)

    async def play_next(self, tracks):
        """Plays songs now, and then goes on with the queue."""
        async with self.lock:
            self.remember()
            entries = self.queue.insert_next(tracks)
            self.changed("queue")
            if entries:
                self.queue.current = entries[0]["uid"]
                await self._restart(True)

    async def play_seed(self, track):
        """Plays one song now and clears what follows so recommended songs can fill in."""
        async with self.lock:
            self.remember()
            entries = self.queue.insert_next([track])
            self.queue.current = entries[0]["uid"]
            self.queue.clear_upcoming()
            self.changed("queue")
            await self._restart(True)

    async def replace_upcoming(self, tracks):
        """Replaces what follows the current song without interrupting playback."""
        async with self.lock:
            self.queue.replace_upcoming(tracks)
            self.changed("queue")
            await self._follow()

    async def append(self, tracks):
        async with self.lock:
            self.remember()
            self.queue.append(tracks)
            self.changed("queue")
            await self._follow()

    async def toggle(self, play=None):
        async with self.lock:
            play = not self.playing if play is None else play
            if self.active:
                await self.mpv.call("set_property", "pause", not play)
            elif play and self.queue.entry():
                await self._restart(True, self.position)

    async def step(self, by):
        async with self.lock:
            if by < 0 and self.position > 5:
                return await self._seek(0)
            uid = self.queue.neighbour(by, self.playable)
            if uid is None:
                return await self._seek(0) if by < 0 else None
            self.failures, self.first_failed, self.resumed = 0, None, None
            if uid == self.queue.current:
                await self._seek(0)
            elif self.active:
                await self._load(uid)
            else:
                self.queue.current = uid
                self.changed("queue")
                await self._restart(False)

    async def _seek(self, position):
        self.position = max(0.0, min(position, max(0, self.duration - 1)) if self.duration else position)
        if self.active and self.loaded:
            await self.mpv.call("seek", self.position, "absolute")
        self.changed("position")

    async def seek(self, to=None, by=0):
        async with self.lock:
            await self._seek(to if to is not None else self.position + by)

    async def set_shuffle(self, on=None):
        async with self.lock:
            self.queue.set_shuffle(not self.queue.shuffle if on is None else on)
            self.changed("queue")
            self.changed("state")
            await self._follow()

    async def set_repeat(self, repeat=None):
        """Without a value, the next one: off, all, one."""
        async with self.lock:
            self.queue.repeat = repeat if repeat in REPEATS else REPEATS[(REPEATS.index(self.queue.repeat) + 1) % len(REPEATS)]
            self.changed("state")
            await self._follow()

    async def remove(self, uid):
        async with self.lock:
            if not self.queue.entry(uid):
                return
            self.remember()
            was_playing = self.playing
            last = self.queue.entries[-1]["uid"] == uid
            if self.queue.remove(uid):
                await self._restart(was_playing and not last)
            else:
                await self._follow()
            self.changed("queue")

    async def clear(self):
        """Empties the queue except for the current song, and then that too."""
        async with self.lock:
            if not self.queue.entries:
                return
            self.remember()
            if self.queue.index < len(self.queue.entries) - 1:
                self.queue.clear_upcoming()
                await self._follow()
            else:
                self.queue.replace([])
                await self._restart(False)
            self.changed("queue")

    async def move(self, uid, by):
        async with self.lock:
            if self.queue.move(uid, by):
                self.changed("queue")
                await self._follow()

    async def restore(self, snapshot):
        async with self.lock:
            before = self.queue.current
            self.queue.restore(snapshot)
            self.changed("queue")
            if self.queue.current == before or (self.active and self.queue.entry(before)):
                self.queue.current = before
                await self._follow()
            else:
                await self._restart(snapshot["playing"] or self.playing, snapshot["position"])

    async def set_volume(self, level=None, by=0):
        async with self.lock:
            target = max(0, min(100, round((self.volume + by) if level is None else level)))
            if target != self.volume:
                self.volume = target
                if self.mpv.running:
                    await self.mpv.call("set_property", "volume", self.volume)
                self.changed("state")
            return self.volume

    async def set_sleep_after_song(self, on):
        async with self.lock:
            self.sleep_after_song = bool(on)
            if self.active:
                await self._follow()

    async def library_changed(self):
        """Songs may have got a file, or lost it."""
        async with self.lock:
            self.changed("queue")
            await self._follow()
