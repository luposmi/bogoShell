.pragma library

// Keyboard inspection of calendar days. Each day has an ordered list of items
// { key, kind: "allDay" | "task" | "event", pos, data }. `pos` puts every item on one
// vertical axis in minutes from midnight (all-day and task rows sit above the timeline),
// so moving to another day can keep the same height.

const ALL_DAY_POS = -120;
const TASK_POS = -60;

function dayItems(events, tasks) {
    const items = [];
    for (const ev of (events && events.allDay) || [])
        items.push({ key: "event:" + ev.id, kind: "allDay", pos: ALL_DAY_POS, data: ev });
    for (const task of tasks || [])
        items.push({ key: "task:" + task.uuid, kind: "task", pos: TASK_POS, data: task });
    const timed = ((events && events.timed) || []).slice().sort((a, b) =>
        (a.displayStartMin - b.displayStartMin) || ((a.column || 0) - (b.column || 0)) || (a.displayEndMin - b.displayEndMin));
    for (const ev of timed)
        items.push({ key: "event:" + ev.id, kind: "event", pos: ev.displayStartMin, data: ev });
    return items;
}

function indexOfKey(items, key) {
    for (let i = 0; i < items.length; i++) {
        if (items[i].key === key)
            return i;
    }
    return -1;
}

// The item nearest to `pos`; ties go to the earlier one. Empty days give "".
function closestKey(items, pos) {
    let best = -1;
    for (let i = 0; i < items.length; i++) {
        if (best === -1 || Math.abs(items[i].pos - pos) < Math.abs(items[best].pos - pos))
            best = i;
    }
    return best === -1 ? "" : items[best].key;
}

// Start on the appointment running now, else the next one today, else the first item.
// `nowMin` is minutes since midnight when the day is today, otherwise -1.
function initialKey(items, nowMin) {
    if (items.length === 0)
        return "";
    if (nowMin >= 0) {
        const timed = items.filter(item => item.kind === "event");
        const running = timed.find(item => item.data.displayStartMin <= nowMin && nowMin < item.data.displayEndMin);
        if (running)
            return running.key;
        const next = timed.find(item => item.pos >= nowMin);
        if (next)
            return next.key;
    }
    return items[0].key;
}

// j/k: stop at the first and last item of the day.
function moveVertical(items, key, delta) {
    if (items.length === 0)
        return "";
    const index = indexOfKey(items, key);
    if (index === -1)
        return items[0].key;
    return items[Math.max(0, Math.min(items.length - 1, index + delta))].key;
}

// Keep the selection when it still exists, otherwise take the closest item.
function resolveKey(items, key, pos) {
    return indexOfKey(items, key) !== -1 ? key : closestKey(items, pos);
}

function formatDuration(ms) {
    const totalMinutes = Math.max(0, Math.round(ms / 60000));
    const days = Math.floor(totalMinutes / 1440);
    const hours = Math.floor((totalMinutes % 1440) / 60);
    const minutes = totalMinutes % 60;
    const parts = [];
    if (days)
        parts.push(days + " d");
    if (hours)
        parts.push(hours + " h");
    if (minutes || parts.length === 0)
        parts.push(minutes + " min");
    return parts.slice(0, 2).join(" ");
}

// Where an interval stands relative to now: { state: "upcoming" | "running" | "past", ms }.
function timeState(startMs, endMs, nowMs) {
    if (nowMs < startMs)
        return { state: "upcoming", ms: startMs - nowMs };
    if (nowMs < endMs)
        return { state: "running", ms: endMs - nowMs };
    return { state: "past", ms: nowMs - endMs };
}

function escapeHtml(text) {
    return String(text || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

// Plain text to rich text with clickable links and kept line breaks.
function linkify(text) {
    // Find links in the raw text so escaped entities never become part of a URL
    const source = String(text || "");
    const urlPattern = /https?:\/\/[^\s<>"]+[^\s<>".,;:!?)\]']/g;
    let out = "";
    let last = 0;
    let match;
    while ((match = urlPattern.exec(source)) !== null) {
        out += escapeHtml(source.slice(last, match.index));
        const url = escapeHtml(match[0]);
        out += '<a href="' + url + '">' + url + '</a>';
        last = match.index + match[0].length;
    }
    out += escapeHtml(source.slice(last));
    return out.replace(/\r?\n/g, "<br>");
}
