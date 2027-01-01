"""YouTube Music without an account: search, and public or unlisted playlists."""

import asyncio
from concurrent.futures import ThreadPoolExecutor
import time

from names import LinkError, shown_title

SEARCH_KEPT = 15 * 60
PAUSE = 1.0  # Between two requests


class YtmError(Exception):
    """Its text is shown to the user."""


def seconds(item):
    if item.get("duration_seconds"):
        return item["duration_seconds"]
    parts = str(item.get("duration") or item.get("length") or "0").split(":")
    return sum(int(part) * 60 ** i for i, part in enumerate(reversed(parts))) if all(part.isdigit() for part in parts) else 0


def to_track(item):
    """A song from ytmusicapi, None if it cannot be played."""
    video = item.get("videoId")
    if not video or item.get("isAvailable") is False:
        return None
    thumbnails = item.get("thumbnails") or item.get("thumbnail") or []
    album = item.get("album")
    return {"id": "y:" + video, "source": "ytm", "video": video, "title": shown_title(item.get("title") or ""),
            "artist": ", ".join(artist["name"] for artist in item.get("artists") or [] if artist.get("name")),
            "album": (album.get("name") if isinstance(album, dict) else album) or "", "duration": seconds(item),
            "thumb": thumbnails[-1]["url"] if isinstance(thumbnails, list) and thumbnails else ""}


class Ytm:
    def __init__(self, backoff, factory=None):
        self.backoff = backoff
        self._factory = factory
        self._client = None
        self._thread = ThreadPoolExecutor(1, "ytm")  # One request at a time
        self._last = 0.0
        self._searches = {}  # query → (time, songs)
        self._radios = {}  # video → (time, songs)

    def _connect(self):
        if self._client is None:
            if self._factory is None:
                try:
                    from ytmusicapi import YTMusic
                except ImportError:
                    raise YtmError("python-ytmusicapi is not installed") from None
                self._factory = YTMusic
            self._client = self._factory()  # No account: never pass auth here
        return self._client

    def _ask(self, request):
        if self.backoff.until():
            raise YtmError("YouTube wants a pause")
        time.sleep(max(0.0, self._last + PAUSE - time.monotonic()))
        try:
            return request(self._connect())
        except (YtmError, LinkError):
            raise
        except Exception as error:
            text = f"{type(error).__name__}: {error}"
            if self.backoff.refused(text):
                self.backoff.strike()
                raise YtmError("YouTube wants a pause") from error
            if "ConnectionError" in text or "Timeout" in text or "Max retries" in text:
                raise YtmError("No connection to YouTube Music") from error
            print("ytm:", text, flush=True)
            raise YtmError("YouTube Music gave no usable answer") from error
        finally:
            self._last = time.monotonic()

    async def _run(self, request):
        return await asyncio.get_running_loop().run_in_executor(self._thread, self._ask, request)

    async def search(self, query):
        key = " ".join(query.casefold().split())
        kept = self._searches.get(key)
        if kept and time.monotonic() - kept[0] < SEARCH_KEPT:
            return kept[1]
        found = await self._run(lambda client: client.search(query, filter="songs", limit=20))
        tracks = {track["id"]: track for track in map(to_track, found) if track}
        if len(self._searches) >= 50:
            self._searches.pop(next(iter(self._searches)))
        self._searches[key] = (time.monotonic(), list(tracks.values()))
        return self._searches[key][1]

    async def song(self, video):
        """The song of a link to a video."""
        found = await self._run(lambda client: client.get_watch_playlist(video, limit=1))
        return [track for track in map(to_track, found.get("tracks") or []) if track and track["video"] == video][:1]

    async def radio(self, video, limit=25):
        """YouTube Music's recommended autoplay songs for a video, without repeating the seed itself."""
        kept = self._radios.get(video)
        if kept and time.monotonic() - kept[0] < SEARCH_KEPT:
            return kept[1]
        found = await self._run(lambda client: client.get_watch_playlist(videoId=video, radio=True, limit=limit))
        tracks = {}
        for track in map(to_track, found.get("tracks") or []):
            if track and track["video"] != video and track["id"] not in tracks:
                tracks[track["id"]] = track
        if len(self._radios) >= 30:
            self._radios.pop(next(iter(self._radios)))
        self._radios[video] = (time.monotonic(), list(tracks.values()))
        return self._radios[video][1]

    async def playlist(self, key):
        def request(client):
            if key.startswith("MPREb_"):
                album = client.get_album(key)
                artist = album.get("artists") or []
                return {**album, "author": artist[0] if artist else None, "tracks": [
                    {"thumbnails": album.get("thumbnails"), **{k: v for k, v in item.items() if v}} for item in album["tracks"]]}
            try:
                return client.get_playlist(key, limit=None)
            except (KeyError, TypeError) as error:  # What ytmusicapi makes of a page without the playlist
                raise LinkError("That playlist is private or does not exist. Set it to unlisted to use it here.") from error
        found = await self._run(request)
        author = found.get("author")
        thumbnails = found.get("thumbnails") or []
        return {"id": key, "title": found.get("title") or "Playlist",
                "author": (author.get("name") if isinstance(author, dict) else author) or "",
                "thumb": thumbnails[-1]["url"] if thumbnails else "",
                "tracks": [track for track in map(to_track, found.get("tracks") or []) if track]}
