import QtQuick
import Quickshell
import "services"

ShellRoot {
    id: test
    property int phase: 0
    property int ticks: 0
    readonly property string a: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
    readonly property string b: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
    readonly property string c: "cccccccc-cccc-cccc-cccc-cccccccccccc"
    readonly property string d: "dddddddd-dddd-dddd-dddd-dddddddddddd"

    function check(condition, message) {
        if (!condition) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }

    function stamp(date) {
        return date.toISOString().replace(/[-:]/g, "").replace(/\.\d{3}Z$/, "Z");
    }

    function testCategories() {
        check(Taskwarrior.parseTaskDate("20261130T230000Z").toISOString() === "2026-11-30T23:00:00.000Z", "compact UTC dates");
        check(isNaN(Taskwarrior.parseTaskDate("").getTime()), "missing date is invalid");
        const now = new Date(2026, 10, 29, 12);
        const start = new Date(2026, 10, 29);
        const end = new Date(2026, 10, 30);
        const source = [
            { uuid: "active", start: stamp(now), due: stamp(new Date(start.getTime() - 1000)), urgency: 1 },
            { uuid: "today-start", due: stamp(start), urgency: 3 },
            { uuid: "today-end", due: stamp(new Date(end.getTime() - 1000)), urgency: 3 },
            { uuid: "overdue", due: stamp(new Date(start.getTime() - 1000)), urgency: -1 },
            { uuid: "completed", status: "completed", urgency: 100 },
            { uuid: "invalid-date", due: "invalid", urgency: -5 }
        ];
        for (let i = 0; i < 8; ++i)
            source.push({ uuid: "urgent" + i, urgency: 100 - i, id: i });
        source.push({ uuid: "week-edge", due: stamp(new Date(now.getTime() + 7 * 86400000)), urgency: -2 });
        source.push({ uuid: "outside-week", due: stamp(new Date(now.getTime() + 7 * 86400000 + 1000)), urgency: -3 });
        source.push(source[0]);
        source.unshift({ uuid: "active", due: stamp(start), urgency: 1000 });
        const result = Taskwarrior.categorize(source, now);
        check(result.active.length === 1 && result.active[0].uuid === "active", "active precedence and duplicate UUIDs");
        check(result.today.map(t => t.uuid).join(",") === "today-start,today-end", "local day boundaries and due tie-break");
        check(result.general.map(t => t.uuid).join(",") === "overdue,urgent0,urgent1,urgent2,urgent3,urgent4,urgent5,urgent6,urgent7,week-edge,outside-week,invalid-date", "overdue pinning and all remaining tasks sorted by urgency");
        check(result.general[0].isOverdue, "overdue metadata");
        check(Taskwarrior.compareTasks({ id: 2 }, { id: 1 }) > 0, "missing urgency/due uses ID tie-break");
        check(Taskwarrior.compareTasks({ due: stamp(now) }, {}) < 0, "missing due sorts last");
        const nowMs = now.getTime();
        const dueAt = offset => ({ due: stamp(new Date(nowMs + offset)) });
        check(Taskwarrior.postponeDueExpr(dueAt(-4 * 86400000), "1d", nowMs) === "eod+1d", "4 days overdue pushes back from today");
        check(Taskwarrior.postponeDueExpr(dueAt(-3600000), "1d", nowMs) === "eod+1d", "due earlier today pushes back from today");
        check(Taskwarrior.postponeDueExpr(dueAt(-3600000), "2h", nowMs) === "2h", "past due pushed by hours starts now");
        check(Taskwarrior.postponeDueExpr(dueAt(3600000), "d", nowMs) === "due+1d", "future due pushes back from its due date");
        check(Taskwarrior.postponeDueExpr({}, "2w", nowMs) === "eod+2w", "no due pushes back from today");
        check(Taskwarrior.postponeDueExpr(dueAt(-3600000), "friday", nowMs) === "friday", "dates are used as given");
        const many = [];
        for (let i = 0; i < 12; ++i)
            many.push({ uuid: "late" + i, due: stamp(start), urgency: i });
        const allOverdue = Taskwarrior.categorize(many, end);
        check(allOverdue.general.length === 12 && allOverdue.general[0].uuid === "late11", "overdue tasks are not capped");
        const manyRemaining = [];
        for (let i = 0; i < 14; ++i)
            manyRemaining.push({ uuid: "soon" + i, due: stamp(end), urgency: i });
        check(Taskwarrior.categorize(manyRemaining, now).general.length === 14, "all remaining general tasks are included without cap");
    }

    Component.onCompleted: testCategories()

    Timer {
        interval: 30
        running: true
        repeat: true
        onTriggered: {
            test.ticks++;
            test.check(test.ticks < 400, "service timed out in phase " + test.phase + ": " + Taskwarrior.error);
            if (Quickshell.env("TEST_MISSING_TASK") === "1") {
                if (Taskwarrior.loadError && Taskwarrior.currentJob === null) {
                    test.check(Taskwarrior.loadError.indexOf("Could not start task") !== -1, "missing executable releases the queue");
                    console.log("PASS: categories and missing executable");
                    Qt.quit();
                }
                return;
            }
            if (test.phase === 0 && Taskwarrior.tasks.length === 4 && Taskwarrior.currentJob === null) {
                Taskwarrior.startTask(test.a);
                Taskwarrior.startTask(test.a); // Duplicate keystroke must be ignored.
                Taskwarrior.completeTask(test.b);
                Taskwarrior.stopTask(test.c);
                Taskwarrior.startTask(test.d); // Fixture rejects this mutation.
                test.check(Taskwarrior.pendingStates[test.a] === "starting", "optimistic starting state");
                test.check(Taskwarrior.pendingStates[test.b] === "finishing", "optimistic finishing state");
                test.check(Taskwarrior.pendingStates[test.c] === "stopping", "optimistic stopping state");
                Taskwarrior.refresh();
                Taskwarrior.refresh();
                test.phase = 1;
            } else if (test.phase === 1 && Taskwarrior.tasks.some(t => t.uuid === "remote") && Taskwarrior.currentJob === null) {
                test.check(Object.keys(Taskwarrior.pendingStates).length === 0, "pending states cleared after success and failure");
                test.check(Taskwarrior.tasks.find(t => t.uuid === test.a).start, "started task refreshed");
                test.check(!Taskwarrior.tasks.some(t => t.uuid === test.b), "completed task removed");
                test.check(!Taskwarrior.tasks.find(t => t.uuid === test.c).start, "stopped task refreshed");
                test.check(Taskwarrior.mutationError.indexOf("fixture mutation failed") !== -1, "mutation error remains visible after refresh");
                // The fixture returns malformed output for the next export.
                Taskwarrior.refresh();
                test.phase = 2;
            } else if (test.phase === 2 && Taskwarrior.loadError && Taskwarrior.currentJob === null) {
                test.check(Taskwarrior.tasks.length === 4, "malformed export preserves last good tasks");
                Taskwarrior.refresh();
                test.phase = 3;
            } else if (test.phase === 3 && !Taskwarrior.loadError && Taskwarrior.currentJob === null) {
                console.log("PASS: categories, mutations, errors, refresh and debounced sync");
                Qt.quit();
            }
        }
    }
}
