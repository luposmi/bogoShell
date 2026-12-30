pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var tasks: []
    property var completedTasks: []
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
    property bool syncNeeded: false
    property bool timedOut: false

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
        root.mutationError = "";
        setPending(uuid, state);
        syncDebounce.stop();
        // A sync that has not started yet must wait for the new mutations.
        root.jobs = root.jobs.filter(job => job.kind !== "sync").concat([{
            kind: "mutation",
            uuid: uuid,
            action: action,
            extraArgs: extraArgs || [],
            undoRecord: undoRecord || null,
            refreshCompleted: Boolean(refreshCompletedAfter)
        }]);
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

    function postponeTask(task, rawAmount) {
        if (!task || !task.uuid)
            return;
        const dueExpr = postponeDueExpr(task, rawAmount, Date.now());
        if (!dueExpr)
            return;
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
        if (action.kind === "add") {
            taskAction = "delete";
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
        root.mutationError = "";
        setPending(action.uuid, "undoing");
        syncDebounce.stop();
        root.jobs = root.jobs.filter(job => job.kind !== "sync").concat([{
            kind: "mutation",
            uuid: action.uuid,
            action: taskAction,
            extraArgs: extraArgs,
            isUndo: true,
            restoreUndo: action,
            refreshCompleted: action.kind === "done" || action.kind === "restore"
        }]);
        runNext();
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
        root.jobs = root.jobs.filter(job => job.kind !== "sync").concat([{ kind: "add", args: args }]);
        runNext();
    }

    function runNext() {
        if (root.currentJob !== null || root.jobs.length === 0)
            return;
        root.currentJob = root.jobs[0];
        root.jobs = root.jobs.slice(1);
        root.output = "";
        root.diagnostic = "";
        const job = root.currentJob;
        if (job.kind === "mutation")
            // Changing one instance of a recurring task otherwise asks whether to
            // change all instances, and that question would wait forever.
            taskProcess.command = ["task", "rc.confirmation=off", "rc.recurrence.confirmation=no", "rc.verbose=nothing", job.uuid, job.action].concat(job.extraArgs || []);
        else if (job.kind === "add")
            taskProcess.command = job.args;
        else if (job.kind === "projects")
            taskProcess.command = ["task", "rc.verbose=nothing", "rc.list.all.projects=yes", "_projects"];
        else if (job.kind === "completed")
            taskProcess.command = ["task", "rc.verbose=nothing", "status:completed", "export"];
        else if (job.kind === "sync")
            taskProcess.command = ["task", "rc.verbose=nothing", "sync"];
        else
            taskProcess.command = ["task", "rc.verbose=nothing", "status:pending", "export"];
        root.timedOut = false;
        taskProcess.running = true;
        startWatchdog.restart();
        runWatchdog.restart();
    }

    function finishJob(exitCode) {
        const job = root.currentJob;
        if (!job)
            return;
        startWatchdog.stop();
        runWatchdog.stop();
        const failure = (root.timedOut ? "Taskwarrior did not finish within " + runWatchdog.interval / 1000 + " s and was stopped." : "")
            || root.diagnostic.trim() || root.output.trim() || "Taskwarrior exited with code " + exitCode;
        if (job.kind === "refresh") {
            if (exitCode === 0) {
                try {
                    if (root.output !== root.lastExportOutput) {
                        const exported = JSON.parse(root.output);
                        if (!Array.isArray(exported))
                            throw new Error("Expected a task array");
                        root.lastExportOutput = root.output;
                        root.tasks = exported;
                    }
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
                if (job.isUndo && job.restoreUndo && root.lastAction === null)
                    root.lastAction = job.restoreUndo;
            } else {
                root.syncNeeded = true;
                if (job.kind === "add") {
                    const uuidMatch = root.output.match(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i);
                    if (uuidMatch)
                        root.lastAction = { kind: "add", uuid: uuidMatch[0].toLowerCase() };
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
            root.syncError = exitCode === 0 ? "" : "Sync failed: " + failure;
            const followUp = root.trackCompleted ? [{ kind: "refresh" }, { kind: "completed" }] : [{ kind: "refresh" }];
            root.jobs = followUp.concat(root.jobs.filter(next => next.kind !== "refresh" && (!root.trackCompleted || next.kind !== "completed")));
        }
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
