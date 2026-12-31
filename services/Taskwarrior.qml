pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var tasks: []
    property var completedTasks: []
    // The hidden task behind each repeating one, by uuid: its due date is the series' first date
    property var series: ({})
    // The finished rounds of each repeating task by the same uuid, the oldest first; loaded with completedTasks
    property var history: ({})
    readonly property var chores: collectChores(series, tasks, history, now)
    property var pendingStates: ({})
    property string loadError: ""
    property string mutationError: ""
    property string syncError: ""
    readonly property string error: mutationError || loadError || syncError
    readonly property bool loading: currentJob !== null && (currentJob.kind === "refresh" || currentJob.kind === "completed")
    readonly property bool loadingCompleted: currentJob !== null && currentJob.kind === "completed"
    readonly property bool adding: currentJob !== null && currentJob.kind === "add"
    readonly property bool syncing: currentJob !== null && currentJob.kind === "sync"
    readonly property bool undoing: currentJob !== null && currentJob.isUndo === true
    property bool trackCompleted: false
    property var lastAction: null
    readonly property bool canUndo: lastAction !== null
    property var undoneRepeat: null // Until the next export shows the old task again
    property date now: new Date()
    property var extraProjects: []
    readonly property var projects: collectProjects(tasks, extraProjects)
    readonly property var categories: categorize(tasks, now)
    readonly property var activeTasks: categories.active
    readonly property var todayTasks: categories.today
    readonly property var generalTasks: categories.general

    // Exports and sync share the mutation queue, so this service never runs two
    // TaskChampion commands at once. Coalesce refreshes, but never lose mutations.
    property var jobs: []
    property var currentJob: null
    property string output: ""
    property string diagnostic: ""
    property string lastExportOutput: ""
    property string lastCompletedExportOutput: ""
    // What Taskwarrior makes of dates such as "friday" or "eod+2w", asked for with resolveDate(): "" if it is no date
    property var resolvedDates: ({})
    property bool syncNeeded: false
    property bool timedOut: false
    // For reasons that last, such as no connection for the sync, only the first failure is reported
    signal actionFailed(string title, string message)
    // Changing the repeat makes a new task out of the old one
    signal taskReplaced(string oldUuid, string newUuid)

    function parseTaskDate(value) {
        if (!value)
            return new Date(NaN);
        const iso = String(value).replace(/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$/, "$1-$2-$3T$4:$5:$6Z");
        return new Date(iso);
    }

    function collectProjects(sourceTasks, extra) {
        const seen = new Set();
        const result = [];
        const addName = name => {
            const clean = String(name || "").trim();
            if (!clean || seen.has(clean))
                return;
            seen.add(clean);
            result.push(clean);
        };
        (sourceTasks || []).forEach(task => addName(task && task.project));
        (extra || []).forEach(addName);
        result.sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()));
        return result;
    }

    function dueMs(task) {
        const ms = parseTaskDate(task.due).getTime();
        return isNaN(ms) ? Infinity : ms;
    }

    function compareTasks(a, b) {
        const urgency = (Number(b.urgency) || 0) - (Number(a.urgency) || 0);
        if (urgency !== 0)
            return urgency;
        const aDue = dueMs(a);
        const bDue = dueMs(b);
        if (aDue !== bDue)
            return aDue < bDue ? -1 : 1;
        return (Number(a.id) || 0) - (Number(b.id) || 0);
    }

    // By the day, those without one last
    function compareDue(a, b) {
        const day = task => dueMs(task) === Infinity ? Infinity : dayStart(parseTaskDate(task.due)).getTime();
        const [aDay, bDay] = [day(a), day(b)];
        return aDay === bDay ? compareTasks(a, b) : aDay < bDay ? -1 : 1;
    }

    function categorize(source, date) {
        const start = new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
        const end = new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1).getTime() - 1;
        const seen = new Set();
        const active = [];
        const today = [];
        const overdue = [];
        const remaining = [];
        const rank = task => {
            if (task.start)
                return 0;
            const due = dueMs(task);
            return due >= start && due <= end ? 1 : 2;
        };
        // Honor category precedence even if a caller supplies duplicate UUIDs
        // with different metadata (the normal CLI export is already unique).
        source.slice().sort((a, b) => rank(a) - rank(b)).forEach(task => {
            if (!task.uuid || seen.has(task.uuid) || (task.status && task.status !== "pending"))
                return;
            seen.add(task.uuid);
            const due = dueMs(task);
            const entry = Object.assign({}, task, { isOverdue: due < start });
            if (task.start)
                active.push(entry);
            else if (due >= start && due <= end)
                today.push(entry);
            else if (due < start)
                overdue.push(entry);
            else
                remaining.push(entry);
        });
        active.sort(compareTasks);
        today.sort(compareTasks);
        overdue.sort(compareTasks);
        remaining.sort(compareTasks);
        return {
            active: active,
            today: today,
            general: overdue.concat(remaining)
        };
    }

    function refresh() {
        const current = new Date();
        if (current.getFullYear() !== root.now.getFullYear()
            || current.getMonth() !== root.now.getMonth()
            || current.getDate() !== root.now.getDate()) {
            root.now = current;
        }
        if (!root.jobs.some(job => job.kind === "refresh"))
            root.jobs = root.jobs.concat([{ kind: "refresh" }]);
        runNext();
    }

    function refreshCompleted() {
        if ((root.currentJob && root.currentJob.kind === "completed") || root.jobs.some(job => job.kind === "completed"))
            return;
        root.jobs = root.jobs.concat([{ kind: "completed" }]);
        runNext();
    }

    function setPending(uuid, state) {
        const next = Object.assign({}, root.pendingStates);
        if (state)
            next[uuid] = state;
        else
            delete next[uuid];
        root.pendingStates = next;
    }

    function findTask(uuid) {
        return (root.tasks || []).find(t => t && t.uuid === uuid) || null;
    }

    function enqueueMutation(uuid, action, state, extraArgs, undoRecord, refreshCompletedAfter) {
        if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(uuid) || root.pendingStates[uuid])
            return;
        enqueueCommands(uuid, state, {
            action: action,
            commands: [[uuid, action].concat(extraArgs || [])],
            undoRecord: undoRecord || null,
            refreshCompleted: Boolean(refreshCompletedAfter)
        });
    }

    // Commands of one job, [uuid, action, ...arguments] each, run one after the other until one fails
    function enqueueCommands(uuid, state, job) {
        root.mutationError = "";
        setPending(uuid, state);
        syncDebounce.stop();
        // A sync that has not started yet must wait for the new mutations.
        root.jobs = root.jobs.filter(job => job.kind !== "sync").concat([Object.assign({ kind: "mutation", uuid: uuid }, job)]);
        runNext();
    }

    // Changes one field: description, project, priority, due, until, wait, scheduled, recur, note (the latest one,
    // or a new one) take text, tags and depends an array. An empty value clears the field.
    // Several edits may wait for each other, so what they change is worked out when their turn comes.
    function editTask(uuid, field, value) {
        const state = root.pendingStates[uuid];
        if (!findTask(uuid) || (state && state !== "saving"))
            return false;
        enqueueCommands(uuid, "saving", { action: "modify", edit: { field: field, value: value } });
        return true;
    }

    function latestNote(task) {
        const notes = (task && task.annotations) || [];
        return notes.length > 0 ? notes[notes.length - 1].description : "";
    }

    function editPlan(task, field, value) {
        const uuid = task.uuid;
        const plan = (commands, undoCommands) => ({
            commands: commands,
            undo: { kind: "edit", uuid: uuid, field: field, commands: undoCommands }
        });
        if (field === "recur")
            return repeatPlan(task, value);
        if (field === "tags" || field === "depends") {
            const before = task[field] ? [].concat(task[field]).join(",").split(",") : [];
            const added = value.filter(item => before.indexOf(item) === -1);
            const removed = before.filter(item => value.indexOf(item) === -1);
            if (added.length + removed.length === 0)
                return null;
            const args = (plus, minus) => field === "tags"
                ? plus.map(tag => "+" + tag).concat(minus.map(tag => "-" + tag))
                : ["depends:" + plus.concat(minus.map(id => "-" + id)).join(",")];
            return plan([[uuid, "modify"].concat(args(added, removed))], [[uuid, "modify"].concat(args(removed, added))]);
        }
        if (field === "note") {
            const before = latestNote(task);
            if (value === before)
                return null;
            // The new one first: a failure must not lose the old one
            const swap = (from, to) => (to ? [[uuid, "annotate", "--", to]] : []).concat(from ? [[uuid, "denotate", "--", from]] : []);
            return plan(swap(before, value), swap(value, before));
        }
        const before = String(task[field] || "");
        if (value === before)
            return null;
        if (field === "description")
            return plan([[uuid, "modify", "--", value]], [[uuid, "modify", "--", before]]);
        return plan([[uuid, "modify", field + ":" + value]], [[uuid, "modify", field + ":" + before]]);
    }

    // Taskwarrior can neither remove a repeat nor count a new interval from the visible task. A copy can:
    // the new series starts at the visible task's date, and the old task and series are removed.
    function repeatPlan(task, recur) {
        const parent = root.series[task.parent] || null;
        if (!recur && !task.recur)
            return null;
        const copy = [task.uuid, "duplicate"];
        if (recur)
            copy.push("recur:" + recur);
        const until = parent ? parent.until : task.until;
        if (until)
            copy.push("until:" + until);
        const restore = [task.uuid, "modify", "status:pending"].concat(task.start ? ["start:" + task.start] : []);
        return {
            commands: [copy, [task.uuid, "delete"]].concat(parent ? [[parent.uuid, "delete"]] : []),
            undo: {
                kind: "repeat",
                uuid: task.uuid,
                commands: (parent ? [[parent.uuid, "modify", "status:recurring"]] : []).concat([restore]),
                known: root.tasks.map(t => t.uuid).concat(Object.keys(root.series)),
                description: task.description,
                created: null
            }
        };
    }

    // After the export that follows a changed repeat: Taskwarrior does not say what it made
    function findCreated() {
        const action = root.lastAction;
        if (!action || action.kind !== "repeat" || action.created !== null)
            return;
        const isNew = t => action.known.indexOf(t.uuid) === -1 && t.description === action.description;
        const visible = root.tasks.filter(isNew);
        const created = visible.concat(Object.values(root.series).filter(isNew)).map(t => t.uuid);
        root.lastAction = Object.assign({}, action, { created: created });
        if (visible.length > 0) {
            visible.sort((a, b) => dueMs(a) - dueMs(b));
            root.taskReplaced(action.uuid, visible[0].uuid);
        }
    }

    function dayStart(date) {
        return new Date(date.getFullYear(), date.getMonth(), date.getDate());
    }

    function daysBetween(from, to) {
        return Math.round((dayStart(to).getTime() - dayStart(from).getTime()) / 86400000);
    }

    // The date after one of a series, as Taskwarrior counts it: only these month words keep to the calendar (and
    // after the 31st stay on the 30th), all others are so many times 24 hours, even when the clocks change
    function followingDate(date, recur) {
        const every = duration(recur);
        if (!every || isNaN(date.getTime()))
            return new Date(NaN);
        const word = String(recur).toLowerCase();
        const next = new Date(date.getTime());
        if (every.unit === "weekday") {
            do
                next.setDate(next.getDate() + 1);
            while (next.getDay() % 6 === 0);
        } else if (every.unit === "month" && /^(p?[0-9]+[mq]|p1y|monthly|bimonthly|quarterly|semiannual|yearly|annual|biannual|biyearly)$/.test(word)) {
            next.setDate(1);
            next.setMonth(next.getMonth() + every.count);
            next.setDate(Math.min(date.getDate(), new Date(next.getFullYear(), next.getMonth() + 1, 0).getDate()));
        } else {
            const days = every.unit === "day" ? every.count : /y/.test(word) ? every.count / 12 * 365
                : /q/.test(word) ? every.count / 3 * 91 : every.count * 30;
            next.setTime(next.getTime() + days * 86400000);
        }
        return next;
    }

    // The date a repeating task comes back, after the given one
    function nextInstance(task) {
        const parent = root.series[task.parent];
        let date = parent ? parseTaskDate(parent.due) : new Date(NaN);
        for (let i = 0; i <= (Number(task.imask) || 0); i++)
            date = followingDate(date, task.recur);
        return date;
    }

    // What was finished on the same day counts as one round, due when the first of them was
    function collectRounds(completed) {
        const result = {};
        completed.filter(task => task.parent && task.due && task.end).map(task => ({
            parent: task.parent, due: parseTaskDate(task.due), end: parseTaskDate(task.end)
        })).sort((a, b) => a.end - b.end || a.due - b.due).forEach(({ parent, due, end }) => {
            const rounds = result[parent] || (result[parent] = []);
            const last = rounds[rounds.length - 1];
            if (last && daysBetween(last.end, end) === 0)
                last.due = new Date(Math.min(last.due, due));
            else
                rounds.push({ due: due, end: end });
        });
        for (const rounds of Object.values(result))
            rounds.forEach(round => round.late = Math.max(0, daysBetween(round.due, round.end)));
        return result;
    }

    // One entry for each repeating task, the next to do first:
    //   uuid    of the series
    //   task    what to show. While no round is open, as after finishing one early, a copy of the hidden task with the next date
    //   open    the rounds that finishing it takes: every missed one, or the next. Taskwarrior keeps them as separate tasks.
    //   missed  how many of them were due before today
    //   due     the date of the first one
    //   later   the dates after it, for six weeks and at least one
    //   rounds  the finished ones
    //   state   "started", "late", "today", "done" (it comes back later) or "open" (later, too, but it was not done before)
    //   locked  nothing to finish: no round is open, or the last was finished today and the next is not due
    function collectChores(allSeries, source, finished, date) {
        const today = dayStart(date);
        const byParent = {};
        source.filter(task => task && task.parent && (!task.status || task.status === "pending"))
            .forEach(task => (byParent[task.parent] = byParent[task.parent] || []).push(task));
        const result = [];
        for (const parent of Object.values(allSeries)) {
            const pending = (byParent[parent.uuid] || []).sort((a, b) => dueMs(a) - dueMs(b));
            const first = pending.find(task => task.start) || pending[0] || null;
            const reach = first ? Math.max(today.getTime(), dayStart(parseTaskDate(first.due)).getTime()) : 0;
            const open = pending.filter(task => dayStart(parseTaskDate(task.due)).getTime() <= reach);
            const later = pending.filter(task => !open.includes(task)).map(task => parseTaskDate(task.due));
            // Each made round has a letter in the hidden task's mask: W is one that waits, and so is not among the tasks
            const mask = String(parent.mask || "");
            const made = pending.reduce((count, task) => Math.max(count, (Number(task.imask) || 0) + 1), mask.length);
            const until = parent.until ? parseTaskDate(parent.until) : null;
            const horizon = today.getTime() + 42 * 86400000;
            const index = first ? Number(first.imask) || 0 : made;
            let pushed = false;
            let next = parseTaskDate(parent.due);
            for (let i = 0; i < 20000 && !isNaN(next.getTime()) && !(until && next > until); i++) {
                if (first && i === index)
                    pushed = Math.abs(dueMs(first) - next.getTime()) > 7200000; // The clocks may have changed in between
                if ((i >= made || mask[i] === "W") && next.getTime() > reach) {
                    if (next.getTime() > horizon && later.length > (first ? 0 : 1))
                        break;
                    later.push(next);
                }
                next = followingDate(next, parent.recur);
            }
            later.sort((a, b) => a - b);
            if (!first && later.length === 0)
                continue; // Its last round is over
            const due = first ? parseTaskDate(open[0].due) : later.shift();
            const rounds = finished[parent.uuid] || [];
            const days = daysBetween(date, due);
            const task = Object.assign({}, first || parent, first ? {} : { due: due.toISOString(), status: "pending" }, { isOverdue: due < today });
            result.push({
                uuid: parent.uuid,
                task: task,
                open: open,
                missed: open.filter(task => dueMs(task) < today.getTime()).length,
                due: due,
                later: later,
                rounds: rounds,
                state: task.start ? "started" : days < 0 ? "late" : days === 0 ? "today" : mask[index - 1] === "+" && !pushed ? "done" : "open",
                locked: !first || (!first.start && days > 0 && rounds.length > 0 && daysBetween(rounds[rounds.length - 1].end, date) === 0)
            });
        }
        return result.sort((a, b) => dayStart(a.due) - dayStart(b.due) || compareTasks(a.task, b.task) || (a.uuid < b.uuid ? -1 : 1));
    }

    // Finishes all rounds of a repeating task that are open, as one change
    function completeChore(chore) {
        if (chore.locked || root.pendingStates[chore.task.uuid])
            return;
        const uuids = chore.open.map(task => task.uuid);
        const started = chore.open.filter(task => task.start);
        enqueueCommands(chore.task.uuid, "finishing", {
            action: "done",
            commands: [manyAtOnce(uuids, "done")],
            undoRecord: {
                kind: "done",
                uuid: chore.task.uuid,
                commands: [manyAtOnce(uuids, "modify", "status:pending")].concat(started.map(task => [task.uuid, "modify", "start:" + task.start]))
            }
        });
    }

    // Taskwarrior asks again when three tasks or more are changed, and would wait for the answer
    function manyAtOnce(uuids, ...command) {
        return uuids.concat(uuids.length > 1 ? ["rc.bulk=0"] : [], command);
    }

    function duration(text) {
        const names = {
            daily: [1, "day"], weekly: [7, "day"], sennight: [7, "day"], biweekly: [14, "day"], fortnight: [14, "day"],
            monthly: [1, "month"], bimonthly: [2, "month"], quarterly: [3, "month"], semiannual: [6, "month"],
            yearly: [12, "month"], annual: [12, "month"], biannual: [24, "month"], biyearly: [24, "month"]
        };
        if (String(text).toLowerCase() === "weekdays")
            return { count: 1, unit: "weekday" };
        const units = {
            d: [1, "day"], day: [1, "day"], w: [7, "day"], wk: [7, "day"], week: [7, "day"],
            m: [1, "month"], mo: [1, "month"], mth: [1, "month"], month: [1, "month"], q: [3, "month"], quarter: [3, "month"],
            y: [12, "month"], yr: [12, "month"], year: [12, "month"]
        };
        const word = String(text || "").toLowerCase();
        const match = word.match(/^p?([0-9]*)([a-z]+?)s?$/);
        const found = names[word] || (match && units[match[2]]);
        if (!found)
            return null;
        return { count: found[0] * (names[word] ? 1 : Number(match[1]) || 1), unit: found[1] };
    }

    function resolveDate(expression) {
        if (root.resolvedDates[expression] !== undefined || (root.currentJob && root.currentJob.expression === expression))
            return;
        // Only the latest question counts, and it does not wait for others: it changes nothing
        root.jobs = [{ kind: "calc", expression: expression }].concat(root.jobs.filter(job => job.kind !== "calc"));
        runNext();
    }

    function completeTask(uuid) {
        const prev = findTask(uuid);
        enqueueMutation(uuid, "done", "finishing", [], {
            kind: "done",
            uuid: uuid,
            prevStart: prev && prev.start ? String(prev.start) : ""
        });
    }
    function restoreTask(uuid) {
        enqueueMutation(uuid, "modify", "restoring", ["status:pending"], {
            kind: "restore",
            uuid: uuid
        }, true);
    }
    function startTask(uuid) {
        enqueueMutation(uuid, "start", "starting", [], {
            kind: "start",
            uuid: uuid
        });
    }
    function stopTask(uuid) {
        const prev = findTask(uuid);
        enqueueMutation(uuid, "stop", "stopping", [], {
            kind: "stop",
            uuid: uuid,
            prevStart: prev && prev.start ? String(prev.start) : ""
        });
    }
    function toggleStartTask(task) {
        if (task)
            task.start ? stopTask(task.uuid) : startTask(task.uuid);
    }

    // Returns the due expression for pushing a task back by rawAmount ("1d", "2w",
    // "4h", or any Taskwarrior date). A due date that has already passed, even
    // earlier today, is pushed back from now, so the task always lands in the future.
    function postponeDueExpr(task, rawAmount, nowMs) {
        let val = String(rawAmount || "").trim();
        if (!val)
            return "";
        if (/^[hdwmy]$/.test(val))
            val = "1" + val;
        if (!/^[1-9][0-9]*[hdwmy]$/.test(val))
            return val;
        if (task && task.due && dueMs(task) > nowMs)
            return "due+" + val;
        return val.charAt(val.length - 1) === "h" ? val : "eod+" + val;
    }

    // With several open rounds of a repeating task, all of them go to the new date
    function postponeTask(task, rawAmount, open) {
        if (!task || !task.uuid || root.pendingStates[task.uuid])
            return;
        const dueExpr = postponeDueExpr(open && open.length > 1 ? open[0] : task, rawAmount, Date.now());
        if (!dueExpr)
            return;
        if (open && open.length > 1) {
            enqueueCommands(task.uuid, "postponing", {
                action: "modify",
                commands: [manyAtOnce(open.map(round => round.uuid), "modify", "due:" + dueExpr)],
                undoRecord: { kind: "postpone", uuid: task.uuid, commands: open.map(round => [round.uuid, "modify", "due:" + round.due]) }
            });
            return;
        }
        enqueueMutation(task.uuid, "modify", "postponing", ["due:" + dueExpr], {
            kind: "postpone",
            uuid: task.uuid,
            prevDue: task.due ? String(task.due) : ""
        });
    }

    function undoLastAction() {
        const action = root.lastAction;
        if (!action || !action.uuid)
            return false;
        if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(action.uuid) || root.pendingStates[action.uuid])
            return false;
        let taskAction = "";
        let extraArgs = [];
        let commands = null;
        if ((action.kind === "done" || action.kind === "postpone") && action.commands) {
            taskAction = "modify"; // Several rounds of a repeating task
            commands = action.commands;
        } else if (action.kind === "add") {
            // Of a repeating task the visible one, too
            taskAction = "delete";
            commands = [action.uuid].concat(root.tasks.filter(t => t.parent === action.uuid).map(t => t.uuid)).map(uuid => [uuid, "delete"]);
        } else if (action.kind === "edit") {
            taskAction = "modify";
            commands = action.commands;
        } else if (action.kind === "repeat") {
            if (!action.created)
                return false;
            taskAction = "modify";
            const instances = root.tasks.filter(t => action.created.indexOf(t.parent) !== -1).map(t => t.uuid);
            commands = Array.from(new Set(action.created.concat(instances))).map(uuid => [uuid, "delete"]).concat(action.commands);
        } else if (action.kind === "postpone") {
            taskAction = "modify";
            extraArgs = ["due:" + (action.prevDue || "")];
        } else if (action.kind === "start") {
            taskAction = "stop";
        } else if (action.kind === "stop") {
            if (action.prevStart) {
                taskAction = "modify";
                extraArgs = ["start:" + action.prevStart];
            } else {
                taskAction = "start";
            }
        } else if (action.kind === "done") {
            taskAction = "modify";
            extraArgs = ["status:pending"];
            if (action.prevStart)
                extraArgs.push("start:" + action.prevStart);
        } else if (action.kind === "restore") {
            taskAction = "done";
        } else {
            return false;
        }
        root.lastAction = null;
        enqueueCommands(action.uuid, "undoing", {
            action: taskAction,
            commands: commands || [[action.uuid, taskAction].concat(extraArgs)],
            isUndo: true,
            restoreUndo: action,
            refreshCompleted: action.kind === "done" || action.kind === "restore"
        });
        return true;
    }

    function refreshProjects() {
        if ((root.currentJob && root.currentJob.kind === "projects") || root.jobs.some(job => job.kind === "projects"))
            return;
        root.jobs = root.jobs.concat([{ kind: "projects" }]);
        runNext();
    }

    function addTask(description, priorityOrOptions, project, due) {
        const cleanDesc = String(description || "").trim();
        if (!cleanDesc)
            return;
        const opts = (priorityOrOptions !== null && typeof priorityOrOptions === "object")
            ? priorityOrOptions
            : { priority: priorityOrOptions, project: project, due: due };
        const args = ["task", "rc.confirmation=off", "rc.verbose=new-uuid", "add"];
        const attrNames = ["depends", "due", "end", "entry", "priority", "project", "recur", "scheduled", "start", "until", "wait"];
        for (let i = 0; i < attrNames.length; i++) {
            const name = attrNames[i];
            let val = String(opts[name] || "").trim();
            if (!val)
                continue;
            if (name === "priority") {
                val = val.toUpperCase();
                if (val !== "L" && val !== "M" && val !== "H")
                    continue;
            }
            args.push(name + ":" + val);
        }
        const rawTags = Array.isArray(opts.tags)
            ? opts.tags
            : String(opts.tags || "").split(/\s+/);
        const seenTags = {};
        for (let i = 0; i < rawTags.length; i++) {
            const cleaned = String(rawTags[i] || "").trim().replace(/^\++/, "");
            if (cleaned && !seenTags[cleaned]) {
                seenTags[cleaned] = true;
                args.push("+" + cleaned);
            }
        }
        args.push("--", cleanDesc);
        root.mutationError = "";
        syncDebounce.stop();
        root.jobs = root.jobs.filter(job => job.kind !== "sync").concat([{ kind: "add", args: args, note: String(opts.note || "").trim() }]);
        runNext();
    }

    function failureTitle(job) {
        const task = findTask(job.uuid) || (root.completedTasks || []).find(t => t && t.uuid === job.uuid);
        const name = job.kind === "add" ? job.args[job.args.length - 1] : (task && task.description) || "";
        const what = job.kind === "add" ? "Could not add"
            : job.isUndo ? "Could not undo the change to"
            : job.undoRecord && job.undoRecord.kind === "postpone" ? "Could not push back"
            : job.undoRecord && job.undoRecord.kind === "restore" ? "Could not restore"
            : job.action === "done" ? "Could not finish"
            : job.action === "start" ? "Could not start"
            : job.action === "stop" ? "Could not stop" : "Could not change";
        return what + " " + (name ? "“" + name + "”" : "the task");
    }

    function runNext() {
        if (root.currentJob !== null || root.jobs.length === 0)
            return;
        const job = root.jobs[0];
        root.jobs = root.jobs.slice(1);
        if (job.edit) {
            const task = findTask(job.uuid);
            const plan = task ? editPlan(task, job.edit.field, job.edit.value) : null;
            if (!plan) { // Nothing to change
                setPending(job.uuid, "");
                if (root.syncNeeded)
                    syncDebounce.restart();
                runNext();
                return;
            }
            job.commands = plan.commands;
            job.undoRecord = plan.undo;
        }
        root.currentJob = job;
        if (job.kind === "mutation")
            taskProcess.command = mutationCommand(job.commands.shift());
        else if (job.kind === "add")
            taskProcess.command = job.args;
        else if (job.kind === "calc")
            taskProcess.command = ["task", "rc.verbose=nothing", "calc", job.expression];
        else if (job.kind === "projects")
            taskProcess.command = ["task", "rc.verbose=nothing", "rc.list.all.projects=yes", "_projects"];
        else if (job.kind === "completed")
            taskProcess.command = ["task", "rc.verbose=nothing", "status:completed", "export"];
        else if (job.kind === "sync")
            taskProcess.command = ["task", "rc.verbose=nothing", "sync"];
        else
            taskProcess.command = ["task", "rc.verbose=nothing", "(", "status:pending", "or", "status:recurring", ")", "export"];
        startProcess();
    }

    function startProcess() {
        root.output = "";
        root.diagnostic = "";
        root.timedOut = false;
        taskProcess.running = true;
        startWatchdog.restart();
        runWatchdog.restart();
    }

    // Changing one instance of a recurring task otherwise asks whether to change all
    // instances, and that question would wait forever.
    function mutationCommand(command) {
        return ["task", "rc.confirmation=off", "rc.recurrence.confirmation=no", "rc.verbose=nothing"].concat(command);
    }

    function finishJob(exitCode) {
        const job = root.currentJob;
        if (!job)
            return;
        startWatchdog.stop();
        runWatchdog.stop();
        const failure = (root.timedOut ? "Taskwarrior did not finish within " + runWatchdog.interval / 1000 + " s and was stopped." : "")
            || root.diagnostic.trim() || root.output.trim() || "Taskwarrior exited with code " + exitCode;
        const loadErrorBefore = root.loadError;
        if (exitCode === 0 && (job.kind === "mutation" || job.kind === "add")) {
            const uuidMatch = job.kind === "add" && !job.uuid ? root.output.match(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i) : null;
            if (uuidMatch) {
                job.uuid = uuidMatch[0].toLowerCase();
                job.commands = job.note ? [[job.uuid, "annotate", "--", job.note]] : [];
            }
            if (job.commands && job.commands.length > 0) {
                const next = mutationCommand(job.commands.shift());
                Qt.callLater(() => {
                    taskProcess.command = next;
                    root.startProcess();
                });
                return;
            }
        }
        if (job.kind === "refresh") {
            if (exitCode === 0) {
                try {
                    if (root.output !== root.lastExportOutput) {
                        const exported = JSON.parse(root.output);
                        if (!Array.isArray(exported))
                            throw new Error("Expected a task array");
                        root.lastExportOutput = root.output;
                        const series = {};
                        exported.filter(task => task && task.status === "recurring").forEach(task => series[task.uuid] = task);
                        root.series = series;
                        root.tasks = exported.filter(task => !task || task.status !== "recurring");
                    }
                    findCreated();
                    const undone = root.undoneRepeat;
                    root.undoneRepeat = null;
                    if (undone && undone.created.length > 0)
                        root.taskReplaced(undone.created[0], undone.uuid);
                    root.loadError = "";
                } catch (e) {
                    root.loadError = "Cannot read Taskwarrior tasks: " + e.message;
                }
            } else {
                root.loadError = failure;
            }
        } else if (job.kind === "completed") {
            if (exitCode === 0) {
                try {
                    if (root.output !== root.lastCompletedExportOutput) {
                        const exported = JSON.parse(root.output);
                        if (!Array.isArray(exported))
                            throw new Error("Expected a task array");
                        root.lastCompletedExportOutput = root.output;
                        root.history = collectRounds(exported.filter(task => task && task.status === "completed"));
                        root.completedTasks = exported
                            .filter(task => task && task.uuid && task.status === "completed")
                            .sort((a, b) => {
                                const aTime = parseTaskDate(a.end || a.modified).getTime();
                                const bTime = parseTaskDate(b.end || b.modified).getTime();
                                const aVal = isNaN(aTime) ? 0 : aTime;
                                const bVal = isNaN(bTime) ? 0 : bTime;
                                if (bVal !== aVal)
                                    return bVal - aVal;
                                return String(a.uuid).localeCompare(String(b.uuid));
                            })
                            .slice(0, 15);
                    }
                    root.loadError = "";
                } catch (e) {
                    root.loadError = "Cannot read completed tasks: " + e.message;
                }
            } else {
                root.loadError = failure;
            }
        } else if (job.kind === "calc") {
            const next = Object.assign({}, root.resolvedDates);
            const answer = root.output.trim();
            next[job.expression] = exitCode === 0 && /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$/.test(answer) ? answer : "";
            root.resolvedDates = next;
        } else if (job.kind === "projects") {
            if (exitCode === 0) {
                const parsed = root.output.split(/\r?\n/).map(line => line.trim()).filter(line => line.length > 0);
                if (parsed.join("\n") !== (root.extraProjects || []).join("\n"))
                    root.extraProjects = parsed;
            }
        } else if (job.kind === "mutation" || job.kind === "add") {
            if (job.kind === "mutation")
                setPending(job.uuid, "");
            if (exitCode !== 0) {
                root.mutationError = failure;
                root.actionFailed(failureTitle(job), failure);
                if (job.isUndo && job.restoreUndo && root.lastAction === null)
                    root.lastAction = job.restoreUndo;
            } else {
                root.syncNeeded = true;
                if (job.isUndo && job.restoreUndo.kind === "repeat")
                    root.undoneRepeat = job.restoreUndo;
                if (job.kind === "add") {
                    if (job.uuid)
                        root.lastAction = { kind: "add", uuid: job.uuid };
                } else if (!job.isUndo && job.undoRecord) {
                    root.lastAction = job.undoRecord;
                }
            }
            if (root.syncNeeded)
                syncDebounce.restart();
            // Put the post-mutation export before the next mutation.
            const needCompleted = root.trackCompleted || Boolean(job.refreshCompleted);
            const followUp = needCompleted ? [{ kind: "refresh" }, { kind: "completed" }] : [{ kind: "refresh" }];
            root.jobs = followUp.concat(root.jobs.filter(next => next.kind !== "refresh" && (!needCompleted || next.kind !== "completed")));
        } else {
            root.syncNeeded = false;
            if (exitCode !== 0 && !root.syncError)
                root.actionFailed("Could not sync the tasks", failure);
            root.syncError = exitCode === 0 ? "" : "Sync failed: " + failure;
            const followUp = root.trackCompleted ? [{ kind: "refresh" }, { kind: "completed" }] : [{ kind: "refresh" }];
            root.jobs = followUp.concat(root.jobs.filter(next => next.kind !== "refresh" && (!root.trackCompleted || next.kind !== "completed")));
        }
        if (root.loadError && !loadErrorBefore)
            root.actionFailed("Could not read the tasks", root.loadError);
        root.currentJob = null;
        Qt.callLater(root.runNext);
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    Timer {
        id: syncDebounce
        interval: 1500
        onTriggered: {
            if (root.jobs.some(job => job.kind === "mutation" || job.kind === "add")
                || (root.currentJob && (root.currentJob.kind === "mutation" || root.currentJob.kind === "add"))) {
                restart();
                return;
            }
            if (!root.jobs.some(job => job.kind === "sync"))
                root.jobs = root.jobs.concat([{ kind: "sync" }]);
            root.runNext();
        }
    }

    // Process has no public error signal in this Quickshell version. A missing
    // executable emits no exited signal; release the queue if it never starts.
    Timer {
        id: startWatchdog
        interval: 1000
        onTriggered: {
            if (root.currentJob && !taskProcess.running) {
                root.diagnostic = "Could not start task. Check that Taskwarrior is installed.";
                root.finishJob(-1);
            }
        }
    }

    // A task command that waits for input never exits; stop it so the queue moves on.
    Timer {
        id: runWatchdog
        interval: 60000
        onTriggered: {
            if (root.currentJob && taskProcess.running) {
                root.timedOut = true;
                taskProcess.running = false;
            }
        }
    }

    Process {
        id: taskProcess
        stdout: StdioCollector { onStreamFinished: root.output = text }
        stderr: StdioCollector { onStreamFinished: root.diagnostic = text }
        onExited: (exitCode, exitStatus) => root.finishJob(exitStatus === 0 ? exitCode : -1)
    }
}
