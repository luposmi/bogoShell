pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Shared WebCal / iCalendar service for all calendar UI components.
 * Reads multi-calendar config from `~/.config/illogical-impulse/calendars.json`,
 * caches raw `.ics` feeds offline, and exposes indexed day/upcoming queries.
 */
Singleton {
    id: root

    property var calendars: []
    property var events: []
    property var eventsByDate: ({})
    property bool loading: false
    property string error: ""
    property string backend: ""
    property string windowStart: ""
    property string windowEnd: ""
    property int refreshMinutes: 30
    property int reminderMinutes: 15
    property int revision: 0
    readonly property bool hasConfiguredCalendars: calendars.length > 0

    // Internal sync & reminder state
    property bool _syncRunning: false
    property var _queuedSync: null
    property string _stdoutBuf: ""
    property string _stderrBuf: ""
    property bool _initialNetworkSyncPending: true
    property var _notifiedEvents: ({})
    property bool _notifiedLoaded: false

    function load() {
        // Explicit startup hook for shell.qml so reminders & cache sync run from boot.
    }

    function pad2(n) {
        return n < 10 ? ("0" + n) : String(n);
    }

    function dateKey(date) {
        const d = date instanceof Date ? date : new Date(date);
        if (isNaN(d.getTime()))
            return "";
        return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate());
    }

    function parseDateKey(key) {
        const parts = String(key || "").split("-");
        if (parts.length !== 3)
            return new Date(NaN);
        return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
    }

    function addDays(date, days) {
        const d = new Date(date.getFullYear(), date.getMonth(), date.getDate());
        d.setDate(d.getDate() + days);
        return d;
    }

    function dayBoundsMs(date) {
        const start = new Date(date.getFullYear(), date.getMonth(), date.getDate(), 0, 0, 0, 0);
        const end = new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1, 0, 0, 0, 0);
        return { startMs: start.getTime(), endMs: end.getTime() };
    }

    function _defaultWindow() {
        const today = new Date();
        return {
            start: dateKey(addDays(today, -90)),
            end: dateKey(addDays(today, 180))
        };
    }

    function _indexEvents(eventList) {
        const byDate = {};
        const list = eventList || [];
        for (let i = 0; i < list.length; i++) {
            const ev = list[i];
            if (!ev || !ev.startDate)
                continue;
            const startD = parseDateKey(ev.startDate);
            const endD = parseDateKey(ev.endDate || ev.startDate);
            if (isNaN(startD.getTime()))
                continue;
            const lastD = isNaN(endD.getTime()) || endD < startD ? startD : endD;
            let cursor = startD;
            let guard = 0;
            while (cursor <= lastD && guard < 400) {
                const key = dateKey(cursor);
                if (!byDate[key])
                    byDate[key] = [];
                byDate[key].push(ev);
                cursor = addDays(cursor, 1);
                guard++;
            }
        }
        return byDate;
    }

    /**
     * Pack overlapping timed events into side-by-side columns per connected overlap cluster.
     * Mutates/returns shallow copies with `column` and `columnCount`.
     */
    function _layoutTimedEvents(timedList) {
        if (!timedList || timedList.length === 0)
            return [];

        const sorted = timedList.slice().sort((a, b) => {
            if (a.displayStartMin !== b.displayStartMin)
                return a.displayStartMin - b.displayStartMin;
            return b.displayEndMin - a.displayEndMin;
        });

        const result = [];
        let cluster = [];
        let clusterEnd = -1;

        function flushCluster() {
            if (cluster.length === 0)
                return;
            const colEnds = [];
            for (let i = 0; i < cluster.length; i++) {
                const item = cluster[i];
                let placedCol = -1;
                for (let c = 0; c < colEnds.length; c++) {
                    if (colEnds[c] <= item.displayStartMin) {
                        placedCol = c;
                        colEnds[c] = Math.max(item.displayEndMin, item.displayStartMin + 15);
                        break;
                    }
                }
                if (placedCol === -1) {
                    placedCol = colEnds.length;
                    colEnds.push(Math.max(item.displayEndMin, item.displayStartMin + 15));
                }
                item.column = placedCol;
            }
            const totalCols = Math.max(1, colEnds.length);
            for (let i = 0; i < cluster.length; i++) {
                cluster[i].columnCount = totalCols;
                result.push(cluster[i]);
            }
            cluster = [];
            clusterEnd = -1;
        }

        for (let i = 0; i < sorted.length; i++) {
            const ev = sorted[i];
            const effectiveEnd = Math.max(ev.displayEndMin, ev.displayStartMin + 15);
            if (cluster.length === 0 || ev.displayStartMin < clusterEnd) {
                cluster.push(ev);
                if (effectiveEnd > clusterEnd)
                    clusterEnd = effectiveEnd;
            } else {
                flushCluster();
                cluster.push(ev);
                clusterEnd = effectiveEnd;
            }
        }
        flushCluster();
        return result;
    }

    /**
     * Return `{ allDay: [...], timed: [...] }` for the given Date.
     * Timed items include clipped `displayStartMin`, `displayEndMin`, `column`, `columnCount`.
     */
    function eventsForDate(date) {
        void root.revision;
        const key = dateKey(date);
        const raw = root.eventsByDate[key] || [];
        const bounds = dayBoundsMs(date);
        const allDay = [];
        const timed = [];

        for (let i = 0; i < raw.length; i++) {
            const ev = raw[i];
            if (ev.allDay) {
                allDay.push(ev);
                continue;
            }
            const clippedStart = Math.max(ev.startMs, bounds.startMs);
            const clippedEnd = Math.min(ev.endMs, bounds.endMs);
            const startMin = Math.max(0, Math.min(1440, (clippedStart - bounds.startMs) / 60000));
            let endMin = Math.max(0, Math.min(1440, (clippedEnd - bounds.startMs) / 60000));
            if (endMin <= startMin)
                endMin = Math.min(1440, startMin + 30);

            timed.push({
                id: ev.id,
                uid: ev.uid,
                calendarId: ev.calendarId,
                calendarName: ev.calendarName,
                color: ev.color,
                title: ev.title,
                location: ev.location,
                description: ev.description,
                startMs: ev.startMs,
                endMs: ev.endMs,
                allDay: false,
                startDate: ev.startDate,
                endDate: ev.endDate,
                displayStartMin: startMin,
                displayEndMin: endMin,
                continuesBefore: ev.startMs < bounds.startMs,
                continuesAfter: ev.endMs > bounds.endMs,
                column: 0,
                columnCount: 1
            });
        }

        return {
            allDay: allDay,
            timed: _layoutTimedEvents(timed)
        };
    }

    function calendarColorsForDate(date) {
        void root.revision;
        const key = dateKey(date);
        const raw = root.eventsByDate[key] || [];
        const seen = {};
        const colors = [];
        for (let i = 0; i < raw.length; i++) {
            const col = raw[i].color;
            if (col && !seen[col]) {
                seen[col] = true;
                colors.push(col);
            }
        }
        return colors;
    }

    function upcomingEvents(limit, fromDate) {
        void root.revision;
        const maxCount = limit || 5;
        const nowMs = (fromDate instanceof Date ? fromDate : new Date()).getTime();
        const out = [];
        for (let i = 0; i < root.events.length && out.length < maxCount; i++) {
            const ev = root.events[i];
            if (ev && ev.endMs >= nowMs)
                out.push(ev);
        }
        return out;
    }

    /**
     * Return the next upcoming appointment after `fromDate` (defaults to now).
     * Prefers timed appointments so multi-day all-day events do not shadow the next
     * scheduled meeting; falls back to the next upcoming all-day event if none exist.
     */
    function nextAppointment(fromDate) {
        void root.revision;
        const nowMs = (fromDate instanceof Date ? fromDate : new Date()).getTime();
        let nextAllDay = null;
        for (let i = 0; i < root.events.length; i++) {
            const ev = root.events[i];
            if (!ev)
                continue;
            if (!ev.allDay) {
                if (ev.startMs > nowMs)
                    return ev;
            } else if (!nextAllDay && ev.startMs > nowMs) {
                nextAllDay = ev;
            }
        }
        return nextAllDay;
    }

    function ensureDateInRange(date) {
        const key = dateKey(date);
        if (!key)
            return;
        if (root.windowStart && root.windowEnd && key >= root.windowStart && key <= root.windowEnd)
            return;
        const newStart = (!root.windowStart || key < root.windowStart) ? dateKey(addDays(date, -60)) : root.windowStart;
        const newEnd = (!root.windowEnd || key > root.windowEnd) ? dateKey(addDays(date, 90)) : root.windowEnd;
        _enqueueSync({ start: newStart, end: newEnd, cacheOnly: false, force: false });
    }

    function refresh(force) {
        const win = (root.windowStart && root.windowEnd)
            ? { start: root.windowStart, end: root.windowEnd }
            : _defaultWindow();
        _enqueueSync({ start: win.start, end: win.end, cacheOnly: false, force: Boolean(force) });
    }

    function _enqueueSync(opts) {
        if (root._syncRunning) {
            // Coalesce pending refreshes, keeping force=true and widest date range.
            if (!root._queuedSync) {
                root._queuedSync = opts;
            } else {
                root._queuedSync = {
                    start: opts.start < root._queuedSync.start ? opts.start : root._queuedSync.start,
                    end: opts.end > root._queuedSync.end ? opts.end : root._queuedSync.end,
                    cacheOnly: root._queuedSync.cacheOnly && opts.cacheOnly,
                    force: root._queuedSync.force || opts.force
                };
            }
            return;
        }
        _startSync(opts);
    }

    function _startSync(opts) {
        root._syncRunning = true;
        root.loading = true;
        root._stdoutBuf = "";
        root._stderrBuf = "";
        const cmd = [
            "python3",
            Directories.calendarSyncScriptPath,
            "--config", Directories.calendarConfigPath,
            "--cache-dir", Directories.calendarCachePath,
            "--start", opts.start,
            "--end", opts.end
        ];
        if (opts.cacheOnly)
            cmd.push("--cache-only");
        if (opts.force)
            cmd.push("--force");
        syncProcess.command = cmd;
        syncProcess.running = true;
    }

    Process {
        id: syncProcess
        running: false

        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                root._stdoutBuf += data;
            }
        }

        stderr: SplitParser {
            splitMarker: ""
            onRead: data => {
                root._stderrBuf += data;
            }
        }

        onExited: (exitCode, exitStatus) => {
            root._syncRunning = false;
            root.loading = false;
            const rawText = root._stdoutBuf;
            if (rawText && rawText.length > 0) {
                try {
                    const payload = JSON.parse(rawText);
                    if (payload.error && (!payload.calendars || payload.calendars.length === 0)) {
                        root.error = String(payload.error);
                    } else {
                        root.calendars = payload.calendars || [];
                        root.events = payload.events || [];
                        root.eventsByDate = root._indexEvents(root.events);
                        root.backend = payload.backend || "";
                        root.windowStart = payload.windowStart || root.windowStart;
                        root.windowEnd = payload.windowEnd || root.windowEnd;
                        if (payload.refreshMinutes)
                            root.refreshMinutes = Math.max(1, Number(payload.refreshMinutes) || 30);
                        if (payload.reminderMinutes !== undefined)
                            root.reminderMinutes = Math.max(0, Number(payload.reminderMinutes));
                        const errs = root.calendars
                            .filter(c => c && c.error)
                            .map(c => (c.name || c.id) + ": " + c.error);
                        root.error = errs.join(" · ");
                        root.revision++;
                        root.checkUpcomingReminders();
                    }
                } catch (e) {
                    root.error = "Calendar parse error: " + e;
                }
            } else if (exitCode !== 0) {
                root.error = root._stderrBuf || ("Calendar sync failed (exit " + exitCode + ")");
            }

            if (root._queuedSync) {
                const next = root._queuedSync;
                root._queuedSync = null;
                root._startSync(next);
            } else if (root._initialNetworkSyncPending) {
                root._initialNetworkSyncPending = false;
                root.refresh(false);
            }
        }
    }

    function _formatClockTime(ms) {
        const d = new Date(ms);
        return pad2(d.getHours()) + ":" + pad2(d.getMinutes());
    }

    function _saveNotifiedState() {
        const nowMs = Date.now();
        const cutoffMs = nowMs - 24 * 60 * 60 * 1000;
        const pruned = {};
        for (const k in root._notifiedEvents) {
            if (root._notifiedEvents.hasOwnProperty(k) && Number(root._notifiedEvents[k]) >= cutoffMs)
                pruned[k] = root._notifiedEvents[k];
        }
        root._notifiedEvents = pruned;
        notifiedFileView.setText(JSON.stringify(pruned));
    }

    function checkUpcomingReminders() {
        if (!root._notifiedLoaded || root.reminderMinutes <= 0)
            return;
        const list = root.events || [];
        if (list.length === 0)
            return;

        const nowMs = Date.now();
        const leadMs = root.reminderMinutes * 60 * 1000;
        let changed = false;

        for (let i = 0; i < list.length; i++) {
            const ev = list[i];
            if (!ev || ev.allDay || ev.reminders === false)
                continue;
            const msUntilStart = ev.startMs - nowMs;
            if (msUntilStart <= 0 || msUntilStart > leadMs)
                continue;
            if (root._notifiedEvents[ev.id])
                continue;

            const minsLeft = Math.max(1, Math.round(msUntilStart / 60000));
            const timeRange = _formatClockTime(ev.startMs) + " – " + _formatClockTime(ev.endMs);
            const parts = ["In " + minsLeft + " min", timeRange];
            if (ev.location && ev.location.length > 0)
                parts.push(ev.location);
            const appName = (ev.calendarName && ev.calendarName.length > 0)
                ? ("Calendar · " + ev.calendarName)
                : "Calendar";

            Quickshell.execDetached([
                "notify-send",
                "-a", appName,
                "-i", "x-office-calendar",
                ev.title || "(No title)",
                parts.join(" · ")
            ]);

            root._notifiedEvents[ev.id] = ev.startMs;
            changed = true;
        }

        if (changed)
            root._saveNotifiedState();
    }

    Timer {
        id: reminderTimer
        interval: 30000
        repeat: true
        running: true
        onTriggered: root.checkUpcomingReminders()
    }

    FileView {
        id: notifiedFileView
        path: Qt.resolvedUrl(Directories.calendarNotifiedPath)
        onLoaded: {
            try {
                const parsed = JSON.parse(notifiedFileView.text() || "{}");
                root._notifiedEvents = (parsed && typeof parsed === "object") ? parsed : {};
            } catch (e) {
                root._notifiedEvents = {};
            }
            root._notifiedLoaded = true;
            root.checkUpcomingReminders();
        }
        onLoadFailed: error => {
            root._notifiedEvents = {};
            root._notifiedLoaded = true;
            root.checkUpcomingReminders();
        }
    }

    Timer {
        id: refreshTimer
        interval: Math.max(60000, root.refreshMinutes * 60 * 1000)
        repeat: true
        running: true
        onTriggered: root.refresh(false)
    }

    FileView {
        id: configWatcher
        path: Qt.resolvedUrl(Directories.calendarConfigPath)
        watchChanges: true
        onFileChanged: {
            configReloadDebounce.restart();
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                configWatcher.setText(JSON.stringify({
                    refreshMinutes: 30,
                    calendars: []
                }, null, 2) + "\n");
            }
        }
    }

    Timer {
        id: configReloadDebounce
        interval: 250
        repeat: false
        onTriggered: root.refresh(true)
    }

    Component.onCompleted: {
        const win = _defaultWindow();
        root.windowStart = win.start;
        root.windowEnd = win.end;
        // Fast offline cache load first, then automatic background network sync.
        _enqueueSync({ start: win.start, end: win.end, cacheOnly: true, force: false });
    }
}
