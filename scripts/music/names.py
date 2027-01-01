"""Names and links: comparing songs, searching them, and reading YouTube links."""

import re
import unicodedata
from urllib.parse import parse_qs, urlsplit

VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{11}")
# Said about the upload, not the song: "(Official Video)", "[Lyrics]", "(feat. Somebody)"
NOISE = re.compile(r"[(\[][^)\]]*\b(?:official|video|audio|lyrics?|visuali[sz]er|hd|hq|4k|mv|feat|ft)\b[^)\]]*[)\]]")
UPLOAD = re.compile(r"\s*[(\[](?=[^)\]]*\b(?:official|lyrics?|visuali[sz]er|music video|hd|hq|4k)\b)[^)\]]*[)\]]", re.I)
LETTERS = str.maketrans({"ø": "o", "đ": "d", "ł": "l", "æ": "ae", "œ": "oe", "ı": "i", "’": "'"})


class LinkError(ValueError):
    """A link that cannot be used. Its text is shown to the user."""


def fold(text):
    """Lower case without accents, to compare and search."""
    decomposed = unicodedata.normalize("NFKD", (text or "").casefold().translate(LETTERS))
    return "".join(c for c in decomposed if not unicodedata.combining(c))


def words(text):
    return re.findall(r"[^\W_]+", fold(text))


def shown_title(title):
    """A title without "[Official HD Video]", which only takes up room in a list."""
    return " ".join(UPLOAD.sub(" ", title).split()) or title


def title_key(title):
    return " ".join(words(NOISE.sub(" ", fold(title)))) or fold(title).strip()


def artist_key(artist):
    return frozenset(words(artist)) - {"topic", "feat", "ft", "and", "the", "vevo"}


def same_song(a, b):
    """The same recording, by title, an artist in common and the length."""
    if title_key(a["title"]) != title_key(b["title"]) or not artist_key(a["artist"]) & artist_key(b["artist"]):
        return False
    return not (a["duration"] and b["duration"]) or abs(a["duration"] - b["duration"]) <= 3


def match_score(track, terms):
    """How well a song fits the folded search terms, 0 if one of them is missing."""
    title, artist = fold(track["title"]), fold(track["artist"])
    rest = fold(f"{track.get('album') or ''} {track.get('folder') or ''}")
    score = 0
    for term in terms:
        for text, whole in ((title, 60), (artist, 45), (rest, 15)):
            at = text.find(term)
            if at < 0:
                continue
            starts_word = at == 0 or re.search(r"(?:^|\W)" + re.escape(term), text)
            score += whole if at == 0 else whole * 0.8 if starts_word else whole * 0.4
            break
        else:
            return 0
    if title.startswith(" ".join(terms)):
        score += 40
    return score


def _youtube(text):
    """The parts of a YouTube link, or None."""
    text = text.strip()
    if not text or re.search(r"\s", text):
        return None
    url = urlsplit(text if "://" in text else "https://" + text)
    host = (url.hostname or "").removeprefix("www.").removeprefix("m.")
    if url.scheme not in ("http", "https") or host not in ("youtube.com", "music.youtube.com", "youtu.be"):
        return None
    return host, url.path, parse_qs(url.query)


def video_id(text):
    """The video of a text that is nothing but a YouTube link, or None."""
    parts = _youtube(text or "")
    if not parts:
        return None
    host, path, query = parts
    found = path[1:] if host == "youtu.be" else (query.get("v") or [""])[0]
    return found if VIDEO_ID.fullmatch(found) else None


def file_video_id(name):
    """The video in a file name from yt-dlp ("Song-dQw4w9WgXcQ.mp3", "Song [dQw4w9WgXcQ].m4a"), or None."""
    found = re.search(r"(?:-|\[)([A-Za-z0-9_-]{11})\]?\.[^.]+$", name)
    # Not a word of eleven letters
    if found and (re.search(r"[0-9_-]", found[1]) or re.search(r"[a-z][A-Z].*[a-z]", found[1])):
        return found[1]
    return None


def playlist_id(text):
    """The playlist (or album, "MPREb_…") of a link or a bare id. None if there is none, LinkError if it is one that
    cannot be read without an account."""
    text = (text or "").strip()
    parts = _youtube(text)
    if parts:
        _, path, query = parts
        found = (query.get("list") or [""])[0]
        if not found and path.startswith("/browse/"):
            found = path.split("/")[2]
    elif re.fullmatch(r"(?:VL)?(?:PL|OLAK5uy_|RDCLAK5uy_|MPREb_)[A-Za-z0-9_-]{8,}", text):
        found = text
    else:
        return None
    found = found.removeprefix("VL")
    if not found:
        return None
    if found in ("LM", "LL", "WL"):
        raise LinkError("That playlist is private to your account. Copy its songs to an unlisted playlist and add that one.")
    if found.startswith("RD") and not found.startswith("RDCLAK"):
        raise LinkError("That is an endless mix, not a playlist.")
    if not re.fullmatch(r"[A-Za-z0-9_-]{10,}", found):
        raise LinkError("That is not a playlist link.")
    return found
