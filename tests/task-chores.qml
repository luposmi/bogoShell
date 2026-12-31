import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.clockPopup

// Each step waits until its condition holds and the queue is empty, then checks and types on
ShellRoot {
    id: root
    property var menu: null
    property int step: 0
    property int ticks: 0
    ClockPopup { id: popup }
    TestCase { id: driver; when: false; name: "TaskChores" }

    function check(value, message) {
        if (!value) { console.error("FAIL: step " + root.step + ": " + message); Qt.quit(); throw new Error(message); }
    }
    function chore(name) { return Taskwarrior.chores.find(chore => chore.task.description === name) || null; }
    function rounds(name) { return Taskwarrior.tasks.filter(task => task.description === name); }
    function names() { return root.menu.taskRows.map(row => row.task.description).join(); }
    function dayAfter(days) {
        const now = new Date();
        return Qt.formatDate(new Date(now.getFullYear(), now.getMonth(), now.getDate() + days), "yyyy-MM-dd");
    }
    function day(date) { return Qt.formatDate(date, "yyyy-MM-dd"); }
    function type(text) {
        for (const letter of text)
            driver.keyClick(letter);
    }
    function key(code, modifiers) { driver.keyClick(code, modifiers || Qt.NoModifier); }
    function part(name) { return driver.qtest_results.findChild(root.menu, name); }
    function select(name) {
        root.menu.selectTask(root.menu.taskRows.find(row => row.task.description === name).task.uuid);
    }

    function describe() {
        return JSON.stringify([root.menu?.selectedTask?.description, root.menu?.formMode, root.menu?.field, root.menu?.activeFocus, Taskwarrior.pendingStates,
            Taskwarrior.lastAction, Taskwarrior.error, Taskwarrior.chores.map(chore => [chore.task.description, chore.state, chore.open.length, chore.rounds.length])]);
    }

    readonly property var steps: [
        [() => Taskwarrior.chores.length === 7 && Object.keys(Taskwarrior.history).length === 3 && root.menu.activeFocus, () => {
            for (const task of Taskwarrior.tasks.filter(task => task.description.startsWith("Check"))) {
                const next = Taskwarrior.tasks.find(other => other.parent === task.parent && Number(other.imask) === Number(task.imask) + 1);
                root.check(!next || Taskwarrior.nextInstance(task).getTime() === Taskwarrior.parseTaskDate(next.due).getTime(),
                    task.description + " after " + task.due + ": " + Taskwarrior.nextInstance(task) + " instead of " + (next && next.due));
            }
            root.check(root.rounds("Check monthly").length > 4 && root.rounds("Check 2w").length > 6 && root.rounds("Check weekdays").length > 5, "enough rounds to compare");
            // "/" lists the projects
            root.select("Loose");
            root.type("/");
            root.check(root.menu.listingProjects && root.part("clockProjectList").visible && !root.menu.searchQuery, "/ lists the projects");
            root.check(root.menu.projectEntries.map(entry => entry.name + entry.count).join() === "home5,home.garden2,hosting4,server1,server.hosting1,work1",
                "projects with their sub-projects: " + root.menu.projectEntries.map(entry => entry.name + entry.count));
            root.key(Qt.Key_Down);
            root.check(root.menu.pickMatch === "home.garden" && root.names() === "Cellar,Frost cover", "the one under the cursor is previewed");
            // Letters open the best match at once
            root.type("ho");
            root.check(root.menu.overview && root.menu.shownProject === "home" && root.menu.pickMatches.join() === "home,home.garden,hosting,server.hosting",
                "the beginning of a name comes before that of a sub-project: " + root.menu.pickMatches);
            root.key(Qt.Key_Tab);
            root.check(root.menu.shownProject === "home.garden", "Tab shows the next match");
            root.key(Qt.Key_Backtab);
            root.type(".");
            root.check(root.menu.pickText === "home." && root.menu.shownProject === "home.garden", ". goes on to the sub-projects");
            root.type("x");
            root.check(root.menu.listingProjects && !root.menu.pickMatch, "no match");
            root.key(Qt.Key_Return);
            root.check(root.menu.picking, "Enter does nothing then");
            root.key(Qt.Key_Escape);
            root.check(!root.menu.picking && !root.menu.project && root.menu.selectedTask.description === "Loose" && GlobalStates.clockPopupOpen, "Esc goes back to the old cursor");
            root.type("/home");
            root.key(Qt.Key_Return);
            root.check(root.menu.project === "home" && !root.menu.picking && root.menu.overview && root.part("clockTimeline").visible && !root.part("clockTaskCalendar").visible, "/home opens the project");
            root.check(root.names() === "Cellar,Bath,Bill,Frost cover,Photos", "repeating ones first, each by date: " + root.names());
            root.check(root.part("clockTimelineList").count === 2 && root.menu.listRows.filter(row => row.type === "task").length === 3, "two on the timeline, three below");
            const cellar = root.menu.selectedChore;
            root.check(cellar.open.length === 3 && cellar.missed === 3 && cellar.state === "late", "the missed rounds are one line");
            root.check(root.chore("Bath").rounds.map(round => round.late).join() === "1,0,2", "how late the last rounds were: " + JSON.stringify(root.chore("Bath").rounds));
            // Letters filter, and the action keys stay
            root.type("ph");
            root.check(root.names() === "Photos" && root.menu.overview, "letters filter the project");
            root.key(Qt.Key_Escape);
            root.key(Qt.Key_T, Qt.ShiftModifier);
            root.check(root.menu.draft.project === "home", "a new task belongs to the project");
            root.key(Qt.Key_Escape);
            root.select("Cellar");
            root.key(Qt.Key_Return);
        }],
        [() => root.chore("Cellar").open.length === 1 && root.chore("Cellar").rounds.length === 3, () => {
            const cellar = root.chore("Cellar");
            root.check(root.rounds("Cellar").length === 1 && root.day(cellar.due) === root.dayAfter(5), "Enter finishes all missed rounds, the next is in five days");
            root.check(cellar.state === "done" && cellar.locked && cellar.rounds[2].late === 16, "they count as one, 16 days late: " + JSON.stringify(cellar.rounds));
            root.select("Cellar");
            root.key(Qt.Key_Return);
            root.check(Object.keys(Taskwarrior.pendingStates).length === 0, "a second Enter does nothing");
            root.key(Qt.Key_U, Qt.ShiftModifier);
        }],
        [() => root.chore("Cellar").missed === 3, () => {
            root.check(root.chore("Cellar").rounds.length === 2 && root.chore("Cellar").state === "late", "undo brings all of them back");
            root.select("Cellar");
            root.key(Qt.Key_P, Qt.ShiftModifier);
            root.type("3d");
        }],
        [() => root.chore("Cellar").missed === 0, () => {
            const cellar = root.chore("Cellar");
            root.check(cellar.open.length === 3 && root.day(cellar.due) === root.dayAfter(3) && cellar.state === "open", "pushing back moves all of them: " + JSON.stringify(cellar));
            root.key(Qt.Key_U, Qt.ShiftModifier);
        }],
        [() => root.chore("Cellar").missed === 3, () => {
            root.check(root.day(root.chore("Cellar").due) === root.dayAfter(-16), "undo restores each date");
            root.select("Bath");
            root.key(Qt.Key_S, Qt.ShiftModifier);
        }],
        [() => root.chore("Bath").state === "started", () => {
            root.select("Bath");
            root.key(Qt.Key_Return);
        }],
        [() => root.chore("Bath").open.length === 0 && root.chore("Bath").rounds.length === 4, () => {
            const bath = root.chore("Bath");
            root.check(bath.state === "done" && bath.locked && root.day(bath.due) === root.dayAfter(9), "finished early, it comes back a week after its date: " + bath.due);
            root.select("Bath");
            root.check(!root.menu.canChange, "there is no round to change");
            for (const [code, modifier] of [[Qt.Key_Return, 0], [Qt.Key_Space, 0], [Qt.Key_S, Qt.ShiftModifier], [Qt.Key_P, Qt.ShiftModifier]])
                root.key(code, modifier);
            root.check(!root.menu.formMode && !root.menu.field && Object.keys(Taskwarrior.pendingStates).length === 0 && Taskwarrior.currentJob === null, "so no key does");
            root.key(Qt.Key_U, Qt.ShiftModifier);
        }],
        [() => root.chore("Bath").open.length === 1, () => {
            root.check(root.chore("Bath").state === "started" && root.chore("Bath").rounds.length === 3, "undo brings it back, still started");
            // The calendar and marking tasks need the list
            root.key(Qt.Key_C, Qt.ShiftModifier);
            root.check(root.menu.calendarDay && !root.menu.overview && root.part("clockTaskCalendar").visible && root.menu.listRows.length === 7, "Shift+C shows the project's days");
            root.key(Qt.Key_Escape);
            root.check(root.menu.overview && root.menu.project === "home", "and Esc the timeline again");
            root.type("/ga");
            root.key(Qt.Key_Return);
            root.check(root.menu.project === "home.garden", "the name of a sub-project is enough");
            root.key(Qt.Key_Backspace);
            root.check(root.menu.project === "home", "Backspace goes up");
            root.key(Qt.Key_R, Qt.ShiftModifier);
            root.check(root.menu.shownRepeating && root.menu.taskRows.length === 7 && root.part("clockTaskDetails").wide, "Shift+R shows all repeating tasks");
            root.key(Qt.Key_Escape);
            root.check(root.menu.project === "home" && root.menu.overview, "Esc goes back to the project");
            root.key(Qt.Key_F, Qt.ShiftModifier);
            root.check(root.menu.finishedMode && !root.menu.overview, "Shift+F still shows the finished tasks");
            root.key(Qt.Key_R, Qt.ShiftModifier);
            root.check(root.menu.shownRepeating && !root.menu.finishedMode, "Shift+R works from there, too");
            root.key(Qt.Key_R, Qt.ShiftModifier);
            root.key(Qt.Key_Escape);
            root.check(!root.menu.project && !root.menu.repeating && GlobalStates.clockPopupOpen && !root.menu.overview, "Esc shows all tasks");
            root.type("/server");
            root.key(Qt.Key_Return);
            root.check(!root.menu.overview && root.part("clockTaskCalendar").visible && root.names() === "Rack", "a project without repeating tasks keeps the calendar");
            root.key(Qt.Key_Escape);
            root.key(Qt.Key_Escape);
            root.check(!GlobalStates.clockPopupOpen, "the next Esc closes the menu");
            console.log("PASS: projects and repeating tasks");
            Qt.quit();
        }]
    ]

    Component.onCompleted: {
        Config.blockWrites = true;
        popup.open();
    }
    Timer {
        interval: 60; running: true; repeat: true
        property bool busy: false
        onTriggered: {
            if (busy)
                return;
            if (++root.ticks >= 300)
                root.check(false, "timeout " + root.describe());
            if (!root.menu) {
                root.menu = driver.qtest_results.findChild(popup, "clockTaskController");
                if (root.menu)
                    driver.parent = root.menu;
                return;
            }
            const [ready, act] = root.steps[root.step] ?? [() => false, null];
            if (Taskwarrior.currentJob !== null || Taskwarrior.jobs.length > 0 || !ready())
                return;
            busy = true; // Key presses let the timer run
            try {
                act();
            } catch (error) {
                root.check(false, error.message);
            }
            root.step++;
            busy = false;
        }
    }
}
