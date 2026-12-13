#!/usr/bin/env python3
"""Fetch, cache, and expand WebCal / iCalendar (.ics) feeds into normalized JSON.

Supports multiple calendars with per-calendar colors, conditional HTTP requests
(ETag / Last-Modified), offline caching, and RFC 5545 recurrence expansion.
Uses `icalendar` + `recurring_ical_events` when installed, with a pure-stdlib
fallback parser so basic feeds work out of the box even before those packages
are installed.
"""

from __future__ import annotations

import argparse
import calendar as py_calendar
import datetime as dt
import hashlib
import json
import os
import re
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

try:
    import icalendar  # type: ignore[import-not-found]
    import recurring_ical_events  # type: ignore[import-not-found]

    HAS_ICALENDAR = True
except ImportError:
    icalendar = None
    recurring_ical_events = None
    HAS_ICALENDAR = False


DEFAULT_COLORS = [
    "green",
    "blue",
    "yellow",
    "orange",
]

WINDOWS_TZ_MAP = {
    "W. Europe Standard Time": "Europe/Berlin",
    "Central Europe Standard Time": "Europe/Budapest",
    "Central European Standard Time": "Europe/Warsaw",
    "Romance Standard Time": "Europe/Paris",
    "GMT Standard Time": "Europe/London",
    "Greenwich Standard Time": "Atlantic/Reykjavik",
    "UTC": "UTC",
    "Eastern Standard Time": "America/New_York",
    "Central Standard Time": "America/Chicago",
    "Mountain Standard Time": "America/Denver",
    "Pacific Standard Time": "America/Los_Angeles",
    "Tokyo Standard Time": "Asia/Tokyo",
    "China Standard Time": "Asia/Shanghai",
}

WEEKDAY_MAP = {
    "MO": 0,
    "TU": 1,
    "WE": 2,
    "TH": 3,
    "FR": 4,
    "SA": 5,
    "SU": 6,
}

DURATION_RE = re.compile(
    r"^(?P<sign>[+-])?P(?:(?P<weeks>\d+)W|(?P<days>\d+)D)?(?:T(?:(?P<hours>\d+)H)?(?:(?P<minutes>\d+)M)?(?:(?P<seconds>\d+)S)?)?$"
)


def local_tz() -> dt.tzinfo:
    return dt.datetime.now().astimezone().tzinfo or dt.timezone.utc


def normalize_url(url: str) -> str:
    trimmed = url.strip()
    lower = trimmed.lower()
    if lower.startswith("webcals://"):
        return "https://" + trimmed[len("webcals://") :]
    if lower.startswith("webcal://"):
        return "https://" + trimmed[len("webcal://") :]
    return trimmed


def safe_cache_key(cal_id: str, url: str) -> str:
    slug = re.sub(r"[^a-zA-Z0-9_-]+", "_", cal_id).strip("_")[:32] or "cal"
    digest = hashlib.sha256(url.encode("utf-8")).hexdigest()[:12]
    return f"{slug}_{digest}"


def atomic_write_bytes(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=str(path.parent), prefix=path.name + ".")
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def atomic_write_json(path: Path, payload: dict[str, Any]) -> None:
    atomic_write_bytes(path, json.dumps(payload, indent=2).encode("utf-8"))


def read_json_file(path: Path) -> dict[str, Any]:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}


def load_config(config_path: Path) -> tuple[int, int, list[dict[str, Any]]]:
    if not config_path.exists():
        return 30, 15, []
    raw = json.loads(config_path.read_text(encoding="utf-8"))
    refresh_minutes = max(1, int(raw.get("refreshMinutes", 30) or 30))
    raw_rem = raw.get("reminderMinutes", 15)
    reminder_minutes = max(0, int(raw_rem)) if raw_rem is not None else 15
    raw_cals = raw.get("calendars", [])
    if not isinstance(raw_cals, list):
        raw_cals = []

    calendars: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    for idx, entry in enumerate(raw_cals):
        if not isinstance(entry, dict):
            continue
        url = str(entry.get("url", "") or "").strip()
        if not url:
            continue
        base_id = str(entry.get("id", "") or "").strip()
        if not base_id:
            base_id = hashlib.sha1(url.encode("utf-8")).hexdigest()[:10]
        cal_id = base_id
        suffix = 2
        while cal_id in seen_ids:
            cal_id = f"{base_id}_{suffix}"
            suffix += 1
        seen_ids.add(cal_id)

        name = str(entry.get("name", "") or "").strip() or cal_id
        color = str(entry.get("color", "") or "").strip() or DEFAULT_COLORS[idx % len(DEFAULT_COLORS)]
        enabled = bool(entry.get("enabled", True))
        reminders = bool(entry.get("reminders", True))
        cal_refresh = entry.get("refreshMinutes")
        calendars.append(
            {
                "id": cal_id,
                "name": name,
                "url": normalize_url(url),
                "color": color,
                "enabled": enabled,
                "reminders": reminders,
                "refreshMinutes": max(1, int(cal_refresh)) if cal_refresh else refresh_minutes,
            }
        )
    return refresh_minutes, reminder_minutes, calendars


def fetch_calendar_bytes(
    cal: dict[str, Any],
    cache_dir: Path,
    cache_only: bool,
    force: bool,
    now_ts: float,
) -> tuple[bytes | None, int, bool, str]:
    """Return (raw_ics_bytes, last_synced_ms, from_cache, error_message)."""
    url = cal["url"]
    parsed = urllib.parse.urlparse(url)

    # Local file path or file:// URL
    if parsed.scheme in ("", "file"):
        local_path = Path(urllib.parse.unquote(parsed.path if parsed.scheme == "file" else url)).expanduser()
        try:
            data = local_path.read_bytes()
            mtime_ms = int(local_path.stat().st_mtime * 1000)
            return data, mtime_ms, False, ""
        except OSError as exc:
            return None, 0, False, f"Cannot read local calendar: {exc}"

    key = safe_cache_key(cal["id"], url)
    ics_path = cache_dir / f"{key}.ics"
    meta_path = cache_dir / f"{key}.meta.json"
    meta = read_json_file(meta_path)
    cached_bytes = ics_path.read_bytes() if ics_path.exists() else None
    last_synced_ms = int(meta.get("fetchedAtMs", 0) or 0)
    age_seconds = max(0.0, now_ts - (last_synced_ms / 1000.0)) if last_synced_ms else float("inf")
    refresh_seconds = cal["refreshMinutes"] * 60

    if cache_only:
        return cached_bytes, last_synced_ms, True, ""

    if not force and cached_bytes is not None and age_seconds < refresh_seconds:
        return cached_bytes, last_synced_ms, True, ""

    headers = {
        "User-Agent": "Quickshell-Calendar/1.0",
        "Accept": "text/calendar, text/plain;q=0.9, */*;q=0.1",
    }
    if not force:
        if meta.get("etag"):
            headers["If-None-Match"] = str(meta["etag"])
        if meta.get("lastModified"):
            headers["If-Modified-Since"] = str(meta["lastModified"])

    req = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = resp.read()
            synced_ms = int(now_ts * 1000)
            atomic_write_bytes(ics_path, data)
            atomic_write_json(
                meta_path,
                {
                    "etag": resp.headers.get("ETag", ""),
                    "lastModified": resp.headers.get("Last-Modified", ""),
                    "fetchedAtMs": synced_ms,
                },
            )
            return data, synced_ms, False, ""
    except urllib.error.HTTPError as exc:
        if exc.code == 304 and cached_bytes is not None:
            synced_ms = int(now_ts * 1000)
            meta["fetchedAtMs"] = synced_ms
            atomic_write_json(meta_path, meta)
            return cached_bytes, synced_ms, True, ""
        err = f"HTTP {exc.code}: {exc.reason}"
        return cached_bytes, last_synced_ms, cached_bytes is not None, err
    except Exception as exc:
        err = f"Network error: {exc}"
        return cached_bytes, last_synced_ms, cached_bytes is not None, err


def parse_duration(value: str) -> dt.timedelta | None:
    match = DURATION_RE.match(value.strip())
    if not match:
        return None
    sign = -1 if match.group("sign") == "-" else 1
    weeks = int(match.group("weeks") or 0)
    days = int(match.group("days") or 0)
    hours = int(match.group("hours") or 0)
    minutes = int(match.group("minutes") or 0)
    seconds = int(match.group("seconds") or 0)
    return sign * dt.timedelta(weeks=weeks, days=days, hours=hours, minutes=minutes, seconds=seconds)


def resolve_tz(tzid: str | None, fallback_tz: dt.tzinfo) -> dt.tzinfo:
    if not tzid:
        return fallback_tz
    cleaned = tzid.strip().strip('"')
    cleaned = WINDOWS_TZ_MAP.get(cleaned, cleaned)
    if cleaned.upper() in ("UTC", "GMT", "Z"):
        return dt.timezone.utc
    try:
        return ZoneInfo(cleaned)
    except Exception:
        return fallback_tz


# --- Optional event details (organizer, attendees, links, status, recurrence) ---

CONFERENCE_PROPS = ("X-GOOGLE-CONFERENCE", "X-MICROSOFT-SKYPETEAMSMEETINGURL", "X-MICROSOFT-ONLINEMEETINGCONFLINK")
WEEKDAY_NAMES = {"MO": "Mon", "TU": "Tue", "WE": "Wed", "TH": "Thu", "FR": "Fri", "SA": "Sat", "SU": "Sun"}
FREQ_UNITS = {"DAILY": ("Daily", "day"), "WEEKLY": ("Weekly", "week"), "MONTHLY": ("Monthly", "month"), "YEARLY": ("Yearly", "year")}


def _strip_mailto(value: str) -> str:
    value = str(value or "").strip()
    return value[7:] if value.lower().startswith("mailto:") else value


def make_person(value: str, params: Any) -> dict[str, str]:
    """Normalize an ORGANIZER / ATTENDEE address and its parameters."""
    params = params or {}
    return {
        "name": str(params.get("CN", "") or "").strip(),
        "email": _strip_mailto(value),
        "role": str(params.get("ROLE", "") or "").upper(),
        "status": str(params.get("PARTSTAT", "") or "").upper(),
    }


def _ordinal(n: int) -> str:
    if n == -1:
        return "last"
    suffix = "th" if 10 <= abs(n) % 100 <= 20 else {1: "st", 2: "nd", 3: "rd"}.get(abs(n) % 10, "th")
    return f"{n}{suffix}"


def describe_rrule(rrule: str) -> str:
    """Summarize an RRULE in a short phrase, e.g. "Every 2 weeks on Mon, Wed, 4 times"."""
    parts: dict[str, str] = {}
    for item in str(rrule or "").split(";"):
        if "=" in item:
            key, value = item.split("=", 1)
            parts[key.strip().upper()] = value.strip()
    freq = parts.get("FREQ", "").upper()
    if freq not in FREQ_UNITS:
        return str(rrule or "").strip()
    try:
        interval = max(1, int(parts.get("INTERVAL", "1")))
    except ValueError:
        interval = 1
    adverb, unit = FREQ_UNITS[freq]
    text = adverb if interval == 1 else f"Every {interval} {unit}s"

    days = []
    for token in filter(None, parts.get("BYDAY", "").upper().split(",")):
        match = re.fullmatch(r"([+-]?\d+)?([A-Z]{2})", token)
        if not match or match.group(2) not in WEEKDAY_NAMES:
            continue
        name = WEEKDAY_NAMES[match.group(2)]
        days.append(f"the {_ordinal(int(match.group(1)))} {name}" if match.group(1) else name)
    if days:
        text += " on " + ", ".join(days)
    elif parts.get("BYMONTHDAY"):
        text += " on day " + parts["BYMONTHDAY"].replace(",", ", ")

    if parts.get("UNTIL"):
        until = parts["UNTIL"][:8]
        if re.fullmatch(r"\d{8}", until):
            until = f"{until[:4]}-{until[4:6]}-{until[6:]}"
        text += f", until {until}"
    elif parts.get("COUNT"):
        text += f", {parts['COUNT']} times"
    return text


def event_details(
    organizer: dict[str, str] | None = None,
    attendees: list[dict[str, str]] | None = None,
    url: str = "",
    status: str = "",
    rrule: str = "",
    recurring: bool = False,
    conference_url: str = "",
) -> dict[str, Any]:
    organizer = organizer if organizer and (organizer.get("name") or organizer.get("email")) else None
    return {
        "organizer": organizer,
        "attendees": [a for a in (attendees or []) if a.get("name") or a.get("email")],
        "url": str(url or "").strip(),
        "conferenceUrl": str(conference_url or "").strip(),
        "status": str(status or "").strip().upper(),
        "recurrence": describe_rrule(rrule) if rrule else ("Recurring" if recurring else ""),
    }


def make_event_record(
    cal: dict[str, Any],
    uid: str,
    title: str,
    location: str,
    description: str,
    start_val: dt.datetime | dt.date,
    end_val: dt.datetime | dt.date | None,
    tz: dt.tzinfo,
    details: dict[str, Any] | None = None,
) -> dict[str, Any]:
    is_all_day = isinstance(start_val, dt.date) and not isinstance(start_val, dt.datetime)

    if is_all_day:
        start_d: dt.date = start_val
        if isinstance(end_val, dt.datetime):
            end_d = end_val.astimezone(tz).date()
        elif isinstance(end_val, dt.date):
            # RFC 5545 DTEND for VALUE=DATE is exclusive.
            end_d = end_val - dt.timedelta(days=1)
        else:
            end_d = start_d
        if end_d < start_d:
            end_d = start_d
        start_dt = dt.datetime.combine(start_d, dt.time.min, tzinfo=tz)
        end_dt = dt.datetime.combine(end_d + dt.timedelta(days=1), dt.time.min, tzinfo=tz)
        start_date_str = start_d.isoformat()
        end_date_str = end_d.isoformat()
    else:
        assert isinstance(start_val, dt.datetime)
        start_dt = start_val.astimezone(tz) if start_val.tzinfo else start_val.replace(tzinfo=tz)
        if isinstance(end_val, dt.datetime):
            end_dt = end_val.astimezone(tz) if end_val.tzinfo else end_val.replace(tzinfo=tz)
        elif isinstance(end_val, dt.date):
            end_dt = dt.datetime.combine(end_val, dt.time.min, tzinfo=tz)
        else:
            end_dt = start_dt + dt.timedelta(minutes=30)
        if end_dt < start_dt:
            end_dt = start_dt
        start_date_str = start_dt.date().isoformat()
        # If event ends exactly at midnight (00:00) on a later day, the inclusive last day is previous day.
        if end_dt > start_dt and end_dt.time() == dt.time.min:
            end_date_str = (end_dt.date() - dt.timedelta(days=1)).isoformat()
        else:
            end_date_str = end_dt.date().isoformat()

    start_ms = int(start_dt.timestamp() * 1000)
    end_ms = int(end_dt.timestamp() * 1000)
    event_id = f"{cal['id']}::{uid or title}::{start_ms}"
    return {
        "id": event_id,
        "uid": uid,
        "calendarId": cal["id"],
        "calendarName": cal["name"],
        "color": cal["color"],
        "reminders": bool(cal.get("reminders", True)),
        "title": title or "(No title)",
        "location": location,
        "description": description,
        "startMs": start_ms,
        "endMs": end_ms,
        "allDay": is_all_day,
        "startDate": start_date_str,
        "endDate": end_date_str,
        **(details or event_details()),
    }


def expand_with_icalendar(
    raw: bytes,
    cal: dict[str, Any],
    window_start: dt.date,
    window_end: dt.date,
    tz: dt.tzinfo,
) -> list[dict[str, Any]]:
    assert icalendar is not None and recurring_ical_events is not None
    parsed = icalendar.Calendar.from_ical(raw)
    range_start = dt.datetime.combine(window_start, dt.time.min, tzinfo=tz)
    range_end = dt.datetime.combine(window_end + dt.timedelta(days=1), dt.time.min, tzinfo=tz)
    occurrences = recurring_ical_events.of(parsed).between(range_start, range_end)
    # Expanded occurrences drop RRULE; keep each series' rule from its master event.
    rrules: dict[str, str] = {}
    for master in parsed.walk("VEVENT"):
        rule = master.get("RRULE")
        if rule is not None and master.get("RECURRENCE-ID") is None:
            rrules[str(master.get("UID", "") or "")] = rule.to_ical().decode("utf-8", errors="replace")

    results: list[dict[str, Any]] = []
    for comp in occurrences:
        status = str(comp.get("STATUS", "") or "").upper()
        if status == "CANCELLED":
            continue
        dtstart_prop = comp.get("DTSTART")
        if dtstart_prop is None:
            continue
        start_val = dtstart_prop.dt
        dtend_prop = comp.get("DTEND")
        end_val = dtend_prop.dt if dtend_prop is not None else None
        if end_val is None and comp.get("DURATION") is not None:
            dur = comp.get("DURATION").dt
            if isinstance(dur, dt.timedelta):
                end_val = start_val + dur

        uid = str(comp.get("UID", "") or "")
        title = str(comp.get("SUMMARY", "") or "").strip()
        location = str(comp.get("LOCATION", "") or "").strip()
        description = str(comp.get("DESCRIPTION", "") or "").strip()
        organizer = comp.get("ORGANIZER")
        attendees = comp.get("ATTENDEE") or []
        if not isinstance(attendees, list):
            attendees = [attendees]
        conference = next((str(comp.get(p)) for p in CONFERENCE_PROPS if comp.get(p) is not None), "")
        details = event_details(
            organizer=make_person(str(organizer), organizer.params) if organizer is not None else None,
            attendees=[make_person(str(a), a.params) for a in attendees],
            url=str(comp.get("URL", "") or ""),
            status=status,
            rrule=rrules.get(uid, ""),  # RECURRENCE-ID is set on every expanded occurrence, so it says nothing here
            conference_url=conference,
        )
        results.append(make_event_record(cal, uid, title, location, description, start_val, end_val, tz, details))
    return results


# --- Pure-stdlib RFC 5545 fallback parser ---


def _unescape_ical_text(value: str) -> str:
    return (
        value.replace("\\n", "\n")
        .replace("\\N", "\n")
        .replace("\\,", ",")
        .replace("\\;", ";")
        .replace("\\\\", "\\")
    )


def _unfold_lines(raw: bytes) -> list[str]:
    text = raw.decode("utf-8", errors="replace")
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    lines: list[str] = []
    for line in text.split("\n"):
        if line.startswith((" ", "\t")) and lines:
            lines[-1] += line[1:]
        else:
            lines.append(line)
    return lines


def _parse_prop_line(line: str) -> tuple[str, dict[str, str], str] | None:
    if ":" not in line:
        return None
    head, value = line.split(":", 1)
    parts = head.split(";")
    name = parts[0].strip().upper()
    params: dict[str, str] = {}
    for p in parts[1:]:
        if "=" in p:
            k, v = p.split("=", 1)
            params[k.strip().upper()] = v.strip().strip('"')
    return name, params, value


def _parse_ical_dt(value: str, params: dict[str, str], tz: dt.tzinfo) -> dt.datetime | dt.date | None:
    val = value.strip()
    if params.get("VALUE", "").upper() == "DATE" or (len(val) == 8 and val.isdigit()):
        try:
            return dt.date(int(val[0:4]), int(val[4:6]), int(val[6:8]))
        except ValueError:
            return None

    is_utc = val.endswith("Z")
    core = val[:-1] if is_utc else val
    match = re.match(r"^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})$", core)
    if not match:
        return None
    y, m, d, hh, mm, ss = (int(g) for g in match.groups())
    target_tz = dt.timezone.utc if is_utc else resolve_tz(params.get("TZID"), tz)
    return dt.datetime(y, m, d, hh, mm, ss, tzinfo=target_tz)


def _add_months(base: dt.datetime | dt.date, months: int) -> dt.datetime | dt.date:
    total = (base.month - 1) + months
    year = base.year + total // 12
    month = total % 12 + 1
    day = min(base.day, py_calendar.monthrange(year, month)[1])
    if isinstance(base, dt.datetime):
        return base.replace(year=year, month=month, day=day)
    return dt.date(year, month, day)


def _expand_stdlib_rrule(
    start_val: dt.datetime | dt.date,
    rrule_str: str,
    window_start: dt.date,
    window_end: dt.date,
    tz: dt.tzinfo,
) -> list[dt.datetime | dt.date]:
    parts: dict[str, str] = {}
    for token in rrule_str.strip().split(";"):
        if "=" in token:
            k, v = token.split("=", 1)
            parts[k.strip().upper()] = v.strip().upper()

    freq = parts.get("FREQ", "")
    interval = max(1, int(parts.get("INTERVAL", "1") or "1"))
    count = int(parts["COUNT"]) if "COUNT" in parts and parts["COUNT"].isdigit() else None
    until_val: dt.datetime | dt.date | None = None
    if "UNTIL" in parts:
        until_val = _parse_ical_dt(parts["UNTIL"], {}, tz)

    is_date = isinstance(start_val, dt.date) and not isinstance(start_val, dt.datetime)
    end_limit_dt = dt.datetime.combine(window_end + dt.timedelta(days=1), dt.time.min, tzinfo=tz)

    def after_until(candidate: dt.datetime | dt.date) -> bool:
        if until_val is None:
            return False
        if isinstance(candidate, dt.datetime):
            c_utc = candidate.astimezone(dt.timezone.utc)
            if isinstance(until_val, dt.datetime):
                u_utc = until_val.astimezone(dt.timezone.utc)
            else:
                u_utc = dt.datetime.combine(until_val, dt.time.max, tzinfo=tz).astimezone(dt.timezone.utc)
            return c_utc > u_utc
        u_date = until_val.date() if isinstance(until_val, dt.datetime) else until_val
        return candidate > u_date

    def past_window(candidate: dt.datetime | dt.date) -> bool:
        if isinstance(candidate, dt.datetime):
            return candidate.astimezone(tz) >= end_limit_dt
        return candidate > window_end

    occurrences: list[dt.datetime | dt.date] = []
    emitted = 0
    max_iters = 5000

    if freq == "WEEKLY" and "BYDAY" in parts:
        bydays = sorted(
            {
                WEEKDAY_MAP[tok[-2:]]
                for tok in parts["BYDAY"].split(",")
                if len(tok) >= 2 and tok[-2:] in WEEKDAY_MAP
            }
        )
        if not bydays:
            bydays = [start_val.weekday()]
        start_monday = (start_val.date() if isinstance(start_val, dt.datetime) else start_val) - dt.timedelta(
            days=start_val.weekday()
        )
        week_idx = 0
        while week_idx < max_iters:
            week_start = start_monday + dt.timedelta(weeks=week_idx * interval)
            if week_start > window_end + dt.timedelta(days=7):
                break
            for wd in bydays:
                day_d = week_start + dt.timedelta(days=wd)
                cand: dt.datetime | dt.date = (
                    dt.datetime.combine(day_d, start_val.time(), tzinfo=start_val.tzinfo)
                    if isinstance(start_val, dt.datetime)
                    else day_d
                )
                if cand < start_val:
                    continue
                if after_until(cand) or past_window(cand):
                    return occurrences
                emitted += 1
                occurrences.append(cand)
                if count is not None and emitted >= count:
                    return occurrences
            week_idx += 1
        return occurrences

    cur = start_val
    step = 0
    while step < max_iters:
        if step > 0:
            if freq == "DAILY":
                cur = start_val + dt.timedelta(days=step * interval)
            elif freq == "WEEKLY":
                cur = start_val + dt.timedelta(weeks=step * interval)
            elif freq == "MONTHLY":
                cur = _add_months(start_val, step * interval)
            elif freq == "YEARLY":
                cur = _add_months(start_val, step * interval * 12)
            else:
                break
        if after_until(cur) or past_window(cur):
            break
        occurrences.append(cur)
        emitted += 1
        if count is not None and emitted >= count:
            break
        step += 1

    # Preserve timezone wall time across DST for naive-wall-clock recurrences.
    if not is_date and isinstance(start_val, dt.datetime) and start_val.tzinfo:
        adjusted: list[dt.datetime | dt.date] = []
        for occ in occurrences:
            if isinstance(occ, dt.datetime):
                adjusted.append(
                    dt.datetime(
                        occ.year,
                        occ.month,
                        occ.day,
                        start_val.hour,
                        start_val.minute,
                        start_val.second,
                        tzinfo=start_val.tzinfo,
                    )
                )
            else:
                adjusted.append(occ)
        return adjusted
    return occurrences


def _occurrence_key(val: dt.datetime | dt.date, tz: dt.tzinfo) -> str:
    if isinstance(val, dt.datetime):
        return str(int(val.astimezone(tz).timestamp()))
    return val.isoformat()


def expand_with_stdlib(
    raw: bytes,
    cal: dict[str, Any],
    window_start: dt.date,
    window_end: dt.date,
    tz: dt.tzinfo,
) -> list[dict[str, Any]]:
    lines = _unfold_lines(raw)
    events: list[dict[str, Any]] = []
    in_vevent = False
    cur: dict[str, Any] = {}

    for line in lines:
        upper = line.strip().upper()
        if upper == "BEGIN:VEVENT":
            in_vevent = True
            cur = {"exdates": [], "ATTENDEE": []}
            continue
        if upper == "END:VEVENT":
            if in_vevent:
                events.append(cur)
            in_vevent = False
            cur = {}
            continue
        if not in_vevent:
            continue
        parsed = _parse_prop_line(line)
        if not parsed:
            continue
        name, params, value = parsed
        if name == "EXDATE":
            for item in value.split(","):
                parsed_ex = _parse_ical_dt(item, params, tz)
                if parsed_ex is not None:
                    cur["exdates"].append(parsed_ex)
        elif name in ("DTSTART", "DTEND", "RECURRENCE-ID"):
            cur[name] = _parse_ical_dt(value, params, tz)
        elif name in ("UID", "SUMMARY", "LOCATION", "DESCRIPTION", "RRULE", "DURATION", "STATUS", "URL") or name in CONFERENCE_PROPS:
            cur[name] = value
        elif name == "ORGANIZER":
            cur[name] = make_person(value, params)
        elif name == "ATTENDEE":
            cur["ATTENDEE"].append(make_person(value, params))

    # Track RECURRENCE-ID overrides per UID so master RRULE skips overridden slots.
    overridden: dict[str, set[str]] = {}
    for ev in events:
        uid = ev.get("UID", "")
        rec_id = ev.get("RECURRENCE-ID")
        if uid and rec_id is not None:
            overridden.setdefault(uid, set()).add(_occurrence_key(rec_id, tz))

    win_start_dt = dt.datetime.combine(window_start, dt.time.min, tzinfo=tz)
    win_end_dt = dt.datetime.combine(window_end + dt.timedelta(days=1), dt.time.min, tzinfo=tz)

    results: list[dict[str, Any]] = []
    for ev in events:
        if str(ev.get("STATUS", "")).upper() == "CANCELLED":
            continue
        start_val = ev.get("DTSTART")
        if start_val is None:
            continue
        end_val = ev.get("DTEND")
        delta: dt.timedelta | None = None
        if end_val is not None:
            if isinstance(start_val, dt.datetime) and isinstance(end_val, dt.datetime):
                delta = end_val - start_val
            elif isinstance(start_val, dt.date) and isinstance(end_val, dt.date):
                delta = end_val - start_val
        elif ev.get("DURATION"):
            delta = parse_duration(ev["DURATION"])
            if delta is not None:
                end_val = start_val + delta

        uid = str(ev.get("UID", "") or "")
        title = _unescape_ical_text(str(ev.get("SUMMARY", "") or "")).strip()
        location = _unescape_ical_text(str(ev.get("LOCATION", "") or "")).strip()
        description = _unescape_ical_text(str(ev.get("DESCRIPTION", "") or "")).strip()
        for person in [ev.get("ORGANIZER"), *ev.get("ATTENDEE", [])]:
            if person:
                person["name"] = _unescape_ical_text(person["name"])
        series_rule = ev.get("RRULE") or next(
            (other.get("RRULE", "") for other in events if other.get("UID") == uid and other.get("RRULE")), "")
        details = event_details(
            organizer=ev.get("ORGANIZER"),
            attendees=ev.get("ATTENDEE", []),
            url=ev.get("URL", ""),
            status=ev.get("STATUS", ""),
            rrule=series_rule,
            recurring=ev.get("RECURRENCE-ID") is not None,
            conference_url=next((ev[p] for p in CONFERENCE_PROPS if ev.get(p)), ""),
        )

        rrule = ev.get("RRULE")
        if rrule and ev.get("RECURRENCE-ID") is None:
            excluded = {_occurrence_key(x, tz) for x in ev.get("exdates", [])}
            excluded |= overridden.get(uid, set())
            starts = _expand_stdlib_rrule(start_val, rrule, window_start, window_end, tz)
            for occ_start in starts:
                if _occurrence_key(occ_start, tz) in excluded:
                    continue
                occ_end = (occ_start + delta) if delta is not None else None
                rec = make_event_record(cal, uid, title, location, description, occ_start, occ_end, tz, details)
                if rec["endMs"] > int(win_start_dt.timestamp() * 1000) and rec["startMs"] < int(win_end_dt.timestamp() * 1000):
                    results.append(rec)
        else:
            rec = make_event_record(cal, uid, title, location, description, start_val, end_val, tz, details)
            if rec["endMs"] > int(win_start_dt.timestamp() * 1000) and rec["startMs"] < int(win_end_dt.timestamp() * 1000):
                results.append(rec)
    return results


def sync_calendars(
    config_path: Path,
    cache_dir: Path,
    window_start: dt.date,
    window_end: dt.date,
    cache_only: bool = False,
    force: bool = False,
) -> dict[str, Any]:
    tz = local_tz()
    now_ts = dt.datetime.now(dt.timezone.utc).timestamp()
    refresh_minutes, reminder_minutes, calendars = load_config(config_path)

    cal_statuses: list[dict[str, Any]] = []
    all_events: list[dict[str, Any]] = []

    for cal in calendars:
        if not cal["enabled"]:
            cal_statuses.append(
                {
                    "id": cal["id"],
                    "name": cal["name"],
                    "color": cal["color"],
                    "enabled": False,
                    "lastSyncedMs": 0,
                    "fromCache": True,
                    "error": "",
                }
            )
            continue

        raw, last_synced_ms, from_cache, err = fetch_calendar_bytes(cal, cache_dir, cache_only, force, now_ts)
        parse_err = err
        if raw:
            try:
                if HAS_ICALENDAR:
                    evts = expand_with_icalendar(raw, cal, window_start, window_end, tz)
                else:
                    evts = expand_with_stdlib(raw, cal, window_start, window_end, tz)
                all_events.extend(evts)
            except Exception as exc:
                parse_err = f"Parse error: {exc}" if not parse_err else f"{parse_err}; Parse error: {exc}"

        cal_statuses.append(
            {
                "id": cal["id"],
                "name": cal["name"],
                "color": cal["color"],
                "enabled": True,
                "lastSyncedMs": last_synced_ms,
                "fromCache": from_cache,
                "error": parse_err,
            }
        )

    all_events.sort(key=lambda e: (e["startMs"], not e["allDay"], e["endMs"], e["title"].lower()))
    return {
        "windowStart": window_start.isoformat(),
        "windowEnd": window_end.isoformat(),
        "backend": "icalendar" if HAS_ICALENDAR else "stdlib",
        "generatedAtMs": int(now_ts * 1000),
        "refreshMinutes": refresh_minutes,
        "reminderMinutes": reminder_minutes,
        "calendars": cal_statuses,
        "events": all_events,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Sync and expand WebCal/ICS calendars for Quickshell.")
    parser.add_argument(
        "--config",
        default=str(Path.home() / ".config" / "illogical-impulse" / "calendars.json"),
        help="Path to calendars.json config",
    )
    parser.add_argument(
        "--cache-dir",
        default=str(Path.home() / ".cache" / "quickshell" / "calendar"),
        help="Directory for cached .ics files",
    )
    today = dt.date.today()
    parser.add_argument("--start", default=(today - dt.timedelta(days=90)).isoformat(), help="Window start YYYY-MM-DD")
    parser.add_argument("--end", default=(today + dt.timedelta(days=180)).isoformat(), help="Window end YYYY-MM-DD")
    parser.add_argument("--cache-only", action="store_true", help="Only read cached .ics files (no network)")
    parser.add_argument("--force", action="store_true", help="Ignore cache freshness and re-fetch over HTTP")
    args = parser.parse_args(argv)

    try:
        window_start = dt.date.fromisoformat(args.start)
        window_end = dt.date.fromisoformat(args.end)
    except ValueError as exc:
        print(json.dumps({"error": f"Invalid date range: {exc}", "calendars": [], "events": []}))
        return 1

    try:
        payload = sync_calendars(
            config_path=Path(args.config).expanduser(),
            cache_dir=Path(args.cache_dir).expanduser(),
            window_start=window_start,
            window_end=window_end,
            cache_only=args.cache_only,
            force=args.force,
        )
    except Exception as exc:
        print(json.dumps({"error": str(exc), "calendars": [], "events": []}))
        return 1

    print(json.dumps(payload, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
