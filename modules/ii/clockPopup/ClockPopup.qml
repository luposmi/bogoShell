pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

Scope {
    id: root

    // The bar supplies its screen on click; keyboard/IPC opens use the focused one.
    property var popupScreen: null
    property bool initialized: false
    Timer {
        id: openRefreshTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (!GlobalStates.clockPopupOpen)
                return;
            Taskwarrior.refresh();
            Taskwarrior.refreshProjects();
            Taskwarrior.refreshCompleted();
        }
    }
    Connections {
        target: GlobalStates
        function onClockPopupOpenChanged() {
            if (GlobalStates.clockPopupOpen) {
                root.initialized = true;
                root.popupScreen = GlobalStates.clockPopupScreen
                    || Quickshell.screens.find(screen => screen.name === Hyprland.focusedMonitor?.name) || null;
                openRefreshTimer.restart();
            } else {
                openRefreshTimer.stop();
            }
        }
    }

    LazyLoader {
        id: clockLoader
        active: root.initialized || GlobalStates.clockPopupOpen
        component: PanelWindow {
            id: panelWindow
            visible: GlobalStates.clockPopupOpen
            screen: root.popupScreen
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"
            implicitWidth: Math.min(878, (screen?.width || 1920) - Appearance.sizes.verticalBarWidth - 40)
            implicitHeight: Math.min(864, (screen?.height || 1200) - 40)
            WlrLayershell.namespace: "quickshell:clockPopup"
            WlrLayershell.layer: MenuFocus.layer(panelWindow)
            WlrLayershell.keyboardFocus: MenuFocus.keyboardFocus(panelWindow)
            anchors {
                top: true
                left: !Config.options.bar.bottom
                right: Config.options.bar.bottom
            }
            margins {
                top: 20
                left: Appearance.sizes.verticalBarWidth + 20
                right: Appearance.sizes.verticalBarWidth + 20
            }

            function syncVisibilityState() {
                MenuFocus.track(panelWindow, visible);
                Taskwarrior.trackCompleted = visible; // Repeating tasks show when they were done
                controller.leaveForm();
                controller.leaveCalendar();
                controller.picking = false;
                controller.searching = false;
                controller.finishedMode = false;
                controller.repeating = false;
                controller.project = "";
                controller.urgencyLens = false;
                if (visible) {
                    GlobalFocusGrab.addDismissable(panelWindow);
                    controller.searchQuery = "";
                    controller.selectedUuid = "";
                    controller.selectedPosition = 0;
                    controller.reconcileSelection();
                    taskCalendar.resetView();
                    Qt.callLater(() => controller.forceActiveFocus());
                } else {
                    GlobalFocusGrab.removeDismissable(panelWindow);
                }
            }

            Component.onCompleted: syncVisibilityState()
            onVisibleChanged: syncVisibilityState()
            Component.onDestruction: {
                MenuFocus.remove(panelWindow);
                GlobalFocusGrab.removeDismissable(panelWindow);
            }
            Connections {
                target: GlobalFocusGrab
                function onDismissed() { GlobalStates.clockPopupOpen = false; }
            }

            Rectangle {
                id: controller
                objectName: "clockTaskController"
                anchors.fill: parent
                radius: Appearance.rounding.normal
                color: Appearance.colors.colMenuWindow
                border.width: 1
                border.color: Appearance.colors.colMenuBorder
                clip: true
                focus: true

                MenuShade {
                    radius: controller.radius
                }

                property string searchQuery: ""
                property bool searching: false
                property string selectedUuid: ""
                property int selectedPosition: 0
                property bool selectedTaskStarted: false
                property string selectedTaskDue: ""
                property bool finishedMode: false
                property bool urgencyLens: false
                readonly property bool urgencyLensActive: urgencyLens && !finishedMode && !shownRepeating && !picking && !pickingDepends
                readonly property real rawMaxUrgency: {
                    const list = Taskwarrior.tasks || [];
                    let maxU = 0;
                    for (let i = 0; i < list.length; i++) {
                        const u = Number(list[i]?.urgency) || 0;
                        if (u > maxU)
                            maxU = u;
                    }
                    return maxU;
                }
                readonly property real urgencyAxisMax: Math.max(1, rawMaxUrgency)
                readonly property real urgencyTierMax: Math.max(12, rawMaxUrgency)
                readonly property var urgencyTicks: {
                    const maxU = urgencyAxisMax;
                    const step = maxU <= 8 ? 2 : maxU <= 25 ? 5 : maxU <= 50 ? 10 : maxU <= 120 ? 25 : 50;
                    const ticks = [];
                    for (let v = step; v < maxU; v += step)
                        ticks.push(v);
                    return ticks;
                }

                function urgencyColor(value) {
                    const u = Number(value) || 0;
                    const ratio = Math.max(0, Math.min(1, u / urgencyTierMax));
                    if (ratio >= 0.78)
                        return Appearance.colors.colError;
                    if (ratio >= 0.48)
                        return Appearance.colors.colPaletteOrange;
                    if (ratio >= 0.22)
                        return Appearance.colors.colPaletteYellow;
                    return Appearance.colors.colSubtext;
                }

                function urgencySpineColor(value) {
                    const u = Number(value) || 0;
                    const ratio = Math.max(0, Math.min(1, u / urgencyTierMax));
                    const alpha = ratio >= 0.78 ? 0.92 : ratio >= 0.48 ? 0.82 : ratio >= 0.22 ? 0.70 : Math.max(0.28, 0.30 + ratio * 0.9);
                    return ColorUtils.applyAlpha(urgencyColor(u), alpha);
                }

                function urgencyIsCliff(aboveValue, belowValue) {
                    const drop = (Number(aboveValue) || 0) - (Number(belowValue) || 0);
                    return drop >= 2.2 && drop / Math.max(10, rawMaxUrgency) >= 0.13;
                }

                // Instead of all tasks the menu shows those of a project and its sub-projects, or all repeating ones.
                // Both have the repeating ones on a timeline.
                property string project: ""
                property bool repeating: false
                // "p" looks for a project: its letters open the best match at once, and before the first
                // letter there is a list to choose from
                property bool picking: false
                property string pickText: ""
                property int pickIndex: 0
                property string pickReturn: "" // The task that had the cursor before
                readonly property var projectEntries: picking ? listProjects() : []
                readonly property var pickMatches: picking ? matchProjects(pickText) : []
                readonly property string pickMatch: pickMatches[pickIndex] ?? ""
                readonly property bool listingProjects: picking && !(pickText && pickMatch)
                readonly property string shownProject: picking ? pickMatch : finishedMode || repeating ? "" : project
                readonly property bool shownRepeating: !picking && !finishedMode && repeating
                readonly property var shownChores: shownRepeating ? Taskwarrior.chores
                    : shownProject ? Taskwarrior.chores.filter(chore => TaskText.belongsTo(chore.task, shownProject)) : []
                readonly property var shownOnce: {
                    if (!shownProject)
                        return [];
                    return onceTasks.filter(task => TaskText.belongsTo(task, shownProject)).sort(Taskwarrior.compareDue);
                }
                readonly property var onceTasks: {
                    const series = new Set(Taskwarrior.chores.map(chore => chore.uuid));
                    return Taskwarrior.activeTasks.concat(Taskwarrior.todayTasks, Taskwarrior.generalTasks).filter(task => !series.has(task.parent));
                }
                // The calendar's keys and marking tasks need the list and the calendar
                readonly property bool overview: shownChores.length > 0 && !listingProjects && !calendarDay && !pickingDepends

                // The day under the calendar's cursor while the calendar has the keyboard, otherwise null.
                // The list marks that day's tasks and keeps its own cursor for later.
                property var calendarDay: null
                property int calendarColumn: 0 // The weekday that J and K keep to
                property string dayUuid: ""
                property int dayPosition: 0
                readonly property var dayTasks: calendarDay ? taskRows.map(row => row.task)
                    .filter(task => taskCalendar.sameDay(taskDate(task), calendarDay)) : []
                // If the highlighted task goes away, the one in its place is next
                readonly property var dayTask: dayTasks.find(task => task.uuid === dayUuid)
                    ?? dayTasks[Math.min(dayPosition, dayTasks.length - 1)] ?? null

                // The right side shows the details of the task under the cursor, or its fields ("edit"), or those of a
                // new task ("new"). `field` is the field being typed, "" while its letters are waited for.
                // Pushing back types into the field "postpone", above the details.
                property string formMode: ""
                property string field: ""
                property string input: ""
                property bool cleared: false // Ctrl+U: saving the empty field clears it, instead of leaving it as it was
                property string inputError: ""
                property bool saveWhenResolved: false // Enter was pressed before the typed date was known
                property string editUuid: ""
                property var draft: ({}) // The new task; its dates as local ISO strings
                property var pickedDepends: []
                property bool dependsToggled: false
                property int projectIndex: -1 // Chosen with Tab among the matching projects, -1 for none
                property var pushing: null // A push back that Taskwarrior has not confirmed yet
                property var landed: null // Where the task pushed back last went, until the next key
                // The first letter opens the field, a capital one with Shift
                readonly property var formFields: [
                    { name: "description", label: Translation.tr("name") },
                    { name: "project", label: Translation.tr("Project") },
                    { name: "due", label: Translation.tr("due") },
                    { name: "recur", label: Translation.tr("repeats") },
                    { name: "until", label: Translation.tr("until") },
                    { name: "priority", label: Translation.tr("priority") },
                    { name: "tags", label: Translation.tr("tags") },
                    { name: "depends", label: Translation.tr("Depends on") },
                    { name: "wait", label: Translation.tr("wait") },
                    { name: "scheduled", label: Translation.tr("scheduled") },
                    { name: "note", label: Translation.tr("annotation") }
                ]
                readonly property var dateFields: ["due", "until", "wait", "scheduled"]

                readonly property bool pickingDepends: formMode !== "" && field === "depends"
                readonly property string activeListQuery: pickingDepends ? normalize(input) : searchQuery
                readonly property var rows: buildRows()
                readonly property var taskRows: rows.filter(row => row.type === "task")
                readonly property var listRows: overview ? rows.filter(row => !row.chore && !row.chores) : rows // The others are on the timeline
                readonly property var selectedRow: taskRows.find(row => row.task.uuid === selectedUuid) ?? null
                readonly property var selectedTask: selectedRow?.task ?? null
                readonly property var selectedChore: selectedRow?.chore ?? null
                readonly property var formTask: formMode === "edit" ? Taskwarrior.tasks.find(task => task.uuid === editUuid) ?? null : null
                readonly property string typedExpression: dateExpression(field, input)
                readonly property var typedDate: {
                    const resolved = typedExpression ? Taskwarrior.resolvedDates[typedExpression] : "";
                    return resolved ? new Date(resolved) : null;
                }
                readonly property string typedDateText: typedDate ? TaskText.dateText(typedDate) : ""
                readonly property var projectMatches: field === "project" ? matchingProjects(input) : []
                readonly property string projectMatch: input || projectIndex >= 0 ? projectMatches[Math.max(0, projectIndex)] ?? "" : ""
                // Behind the typed text: the rest of the project's name, the date it means, or the value so far
                readonly property string fieldHint: {
                    if (field === "priority")
                        return "H / M / L / N";
                    if (field === "project" && (input || projectMatch)) {
                        const count = projectMatches.length;
                        return projectMatch ? projectMatch.slice(input.length) + (count > 1 ? "  (" + count + ")" : "") : "  " + Translation.tr("new project");
                    }
                    if (field === "depends")
                        return pickedDepends.length > 0 ? Translation.tr("%1 marked").arg(pickedDepends.length) : (input ? "" : Translation.tr("type to search"));
                    if (input)
                        return field === "recur" ? (Taskwarrior.duration(input) ? TaskText.repeatText(input) : "") : typedDateText;
                    return cleared ? Translation.tr("none") : fieldText(field);
                }
                readonly property string fieldNotice: {
                    const repeats = Boolean(formTask?.recur);
                    if (field === "recur")
                        return repeats ? Translation.tr("The series starts again from this task's date.")
                            : Translation.tr("Such as 2w or monthly, counted from the due date.");
                    if (field === "until")
                        return Translation.tr("The task is deleted on that day.");
                    if (field === "wait")
                        return Translation.tr("Hidden from the list until then.");
                    return repeats ? Translation.tr("Changes only this one. The rest of the series stays as it is.") : "";
                }
                // Where the selected row was on screen before the rows changed, NaN once it is back there
                property real keptOffset: NaN
                onListRowsChanged: {
                    if (taskList.currentItem)
                        keptOffset = taskList.currentItem.y - taskList.contentY;
                    taskList.model = listRows;
                }
                onTaskRowsChanged: Qt.callLater(reconcileSelection)
                // If the search leaves out the task under the cursor, the first match gets it
                onActiveListQueryChanged: selectedPosition = 0

                // Not those that are finished, nor a repeating one without an open round
                readonly property bool canChange: !finishedMode && selectedTask !== null && !(selectedChore && selectedChore.open.length === 0)

                function normalize(value) { return String(value || "").replace(/\s+/g, "").toLowerCase(); }

                function matchingProjects(prefix) {
                    const lower = String(prefix || "").toLowerCase();
                    return (Taskwarrior.projects || []).filter(name => name.toLowerCase().indexOf(lower) === 0);
                }

                // Days, weeks, months and years count to the end of the day, but for the dates from which on
                // something holds; hours count from now
                function dateExpression(name, text) {
                    const value = String(text || "").trim().replace(/^\{|\}$/g, "").trim();
                    const match = value.match(/^([0-9]*)([hdwmy])$/);
                    if (name === "postpone")
                        return match || /^[0-9]+$/.test(value) ? "" : value;
                    if (!dateFields.includes(name) || !value)
                        return "";
                    if (!match)
                        return value;
                    const start = match[2] === "h" ? "now" : name === "wait" || name === "scheduled" ? "today" : "eod";
                    return start + "+" + (match[1] || "1") + match[2];
                }

                // The raw value in the edited or new task; tags and depends as arrays
                function fieldValue(name) {
                    const source = (formMode === "new" ? draft : formTask) || {};
                    if (name === "tags")
                        return source.tags || [];
                    if (name === "depends")
                        return TaskText.dependsOn(source);
                    if (name === "note" && formMode === "edit")
                        return Taskwarrior.latestNote(source);
                    return String(source[name] || "");
                }

                function fieldText(name) {
                    const value = fieldValue(name);
                    if (dateFields.includes(name))
                        return TaskText.dateText(Taskwarrior.parseTaskDate(value));
                    if (name === "tags")
                        return TaskText.tagsText(value);
                    if (name === "depends")
                        return TaskText.taskNames(value).join(", ");
                    return name === "recur" ? TaskText.repeatText(value)
                        : name === "priority" ? TaskText.priorityText(value) : value;
                }

                function startEdit() {
                    if (!canChange || Taskwarrior.pendingStates[selectedUuid])
                        return;
                    closeField();
                    editUuid = selectedUuid;
                    formMode = "edit";
                }

                function startNew() {
                    leaveForm();
                    searching = false;
                    searchQuery = "";
                    const now = new Date();
                    draft = Object.assign({ due: Qt.formatDate(now, "yyyy-MM-dd") + "T23:59:59" }, shownProject ? { project: shownProject } : {});
                    formMode = "new";
                    Taskwarrior.refreshProjects();
                    openField("description");
                }

                function leaveForm() {
                    const edited = formMode === "edit";
                    closeField();
                    formMode = "";
                    editUuid = "";
                    draft = {};
                    if (edited)
                        Qt.callLater(reconcileSelection);
                }

                function openField(name) {
                    if (field)
                        closeField();
                    Taskwarrior.resolvedDates = {}; // "now" moves on
                    projectIndex = -1;
                    if (name === "depends") {
                        pickedDepends = fieldValue(name);
                        dependsToggled = false;
                    }
                    input = name === "tags" ? fieldValue(name).join(" ")
                        : name === "description" || name === "note" ? fieldValue(name) : "";
                    field = name;
                }

                function closeField() {
                    field = "";
                    input = "";
                    cleared = false;
                    inputError = "";
                    saveWhenResolved = false;
                    controller.forceActiveFocus();
                }

                function inputEdited(text) {
                    input = text;
                    cleared = false;
                    inputError = "";
                    saveWhenResolved = false;
                    projectIndex = -1;
                    if (field === "postpone" && /^(?:[1-9][0-9]*)?[hdwmy]$/.test(text.trim()))
                        savePostpone(text.trim());
                    else if (typedExpression)
                        Taskwarrior.resolveDate(typedExpression);
                }

                // The typed date, or null while it is unknown (the field is saved when it is known) or wrong
                function takeTypedDate() {
                    const resolved = Taskwarrior.resolvedDates[typedExpression];
                    if (resolved === undefined) {
                        saveWhenResolved = true;
                        Taskwarrior.resolveDate(typedExpression);
                    } else if (!resolved) {
                        inputError = Translation.tr("“%1” is not a date.").arg(input.trim());
                    }
                    return resolved ? new Date(resolved) : null; // typedDate may be a step behind
                }

                function saveField() {
                    const name = field;
                    const text = input.trim();
                    if (name === "postpone") {
                        if (!text)
                            closeField();
                        else if (/^[0-9]+$/.test(text))
                            inputError = Translation.tr("Add h, d, w, m or y.");
                        else if (takeTypedDate())
                            savePostpone(Taskwarrior.resolvedDates[typedExpression]);
                        return;
                    }
                    if (name === "description") {
                        if (text)
                            setField(name, text);
                        else
                            inputError = Translation.tr("A task needs a name.");
                        return;
                    }
                    if (name === "note" || name === "tags") {
                        setField(name, name === "note" ? text
                            : Array.from(new Set(text.split(/\s+/).map(tag => tag.replace(/^[+#]+/, "")).filter(tag => tag))));
                        return;
                    }
                    if (name === "depends") {
                        // Enter also takes the task under the cursor, if it was searched for or nothing else is marked
                        if (text && selectedTask && !pickedDepends.includes(selectedUuid))
                            toggleDepends(selectedTask);
                        else if (text && !selectedTask) {
                            inputError = Translation.tr("No matching tasks");
                            return;
                        }
                        setField(name, pickedDepends);
                        return;
                    }
                    const chosen = name === "project" ? projectMatch || text.replace(/^\{|\}$/g, "").trim() : text;
                    if (!chosen && !cleared) {
                        closeField();
                        return;
                    }
                    if (!chosen && name === "due" && fieldValue("recur")) {
                        inputError = Translation.tr("A repeating task needs a due date.");
                        return;
                    }
                    if (name === "recur" && !canRepeat(chosen))
                        return;
                    if (chosen && dateFields.includes(name)) {
                        const date = takeTypedDate();
                        if (!date)
                            return;
                        if (name === "until" && date.getTime() <= Date.now()) {
                            inputError = Translation.tr("That has passed: Taskwarrior would delete the task at once.");
                            return;
                        }
                        setField(name, Taskwarrior.resolvedDates[typedExpression]);
                        return;
                    }
                    setField(name, chosen);
                }

                function canRepeat(interval) {
                    if (interval && !fieldValue("due")) {
                        inputError = Translation.tr("A repeating task needs a due date.");
                        return false;
                    }
                    // The repeat makes a new task, which the others would not know
                    const waiting = formTask ? TaskText.blockedBy(formTask) : [];
                    if (waiting.length > 0) {
                        inputError = Translation.tr("“%1” depends on this task, so its repeat cannot change.").arg(waiting[0]);
                        return false;
                    }
                    return true;
                }

                function setField(name, value) {
                    if (formMode === "new")
                        draft = Object.assign({}, draft, { [name]: value });
                    else if (formTask)
                        Taskwarrior.editTask(editUuid, name, value);
                    closeField();
                }

                function submitNew(keepAdding) {
                    const description = String(draft.description || "").trim();
                    if (!description) {
                        if (field !== "description")
                            openField("description");
                        inputError = Translation.tr("A task needs a name.");
                        return;
                    }
                    if (draft.recur && !draft.due) {
                        if (field !== "due")
                            openField("due");
                        inputError = Translation.tr("A repeating task needs a due date.");
                        return;
                    }
                    Taskwarrior.addTask(description, Object.assign({}, draft, { depends: TaskText.dependsOn(draft).join(",") }));
                    if (keepAdding) {
                        draft = Object.assign({}, draft, { description: "", note: "" });
                        openField("description");
                    } else {
                        leaveForm();
                    }
                }

                function toggleDepends(task) {
                    pickedDepends = pickedDepends.includes(task.uuid) ? pickedDepends.filter(uuid => uuid !== task.uuid)
                        : pickedDepends.concat([task.uuid]);
                    dependsToggled = true;
                }

                function startPostpone() {
                    if (!canChange || Taskwarrior.pendingStates[selectedUuid])
                        return;
                    openField("postpone");
                }

                function savePostpone(amount) {
                    const task = selectedTask;
                    const open = selectedChore?.open;
                    const typed = input.trim();
                    closeField();
                    if (!task)
                        return;
                    pushing = {
                        uuid: task.uuid,
                        from: String(task.due || ""),
                        fromRow: selectedPosition + 1,
                        amount: /^[0-9]*[hdwmy]$/.test(typed) ? typed : ""
                    };
                    Taskwarrior.postponeTask(task, amount, open);
                }

                function checkLanding() {
                    if (!pushing)
                        return;
                    const task = Taskwarrior.tasks.find(task => task.uuid === pushing.uuid);
                    if (!task || String(task.due || "") === pushing.from) {
                        if (!task || Taskwarrior.mutationError)
                            pushing = null;
                        return;
                    }
                    landed = Object.assign({}, pushing, {
                        to: task.due,
                        project: task.project || "",
                        description: task.description,
                        toRow: taskRows.findIndex(row => row.task.uuid === task.uuid) + 1
                    });
                    pushing = null;
                }

                Connections {
                    target: Taskwarrior
                    function onTaskReplaced(oldUuid, newUuid) {
                        if (controller.editUuid === oldUuid)
                            controller.editUuid = newUuid;
                        if (controller.selectedUuid === oldUuid)
                            controller.selectedUuid = newUuid;
                        if (controller.dayUuid === oldUuid)
                            controller.dayUuid = newUuid;
                    }
                    function onResolvedDatesChanged() {
                        if (controller.saveWhenResolved && Taskwarrior.resolvedDates[controller.typedExpression] !== undefined) {
                            controller.saveWhenResolved = false;
                            controller.saveField();
                        }
                    }
                }

                function buildRows() {
                    const result = [];
                    const q = activeListQuery;
                    const sections = (shownProject || shownRepeating) && !pickingDepends
                        ? [
                            { title: Translation.tr("Repeating"), icon: "event_repeat", chores: true, tasks: shownChores.map(chore => chore.task) },
                            { title: Translation.tr("Once"), icon: "checklist", tasks: shownOnce }
                        ]
                        : finishedMode
                        ? [{ title: Translation.tr("Finished"), icon: "task_alt", tasks: Taskwarrior.completedTasks }]
                        : [
                            { title: Translation.tr("Active"), icon: "play_circle", tasks: Taskwarrior.activeTasks },
                            { title: Translation.tr("Today"), icon: "today", tasks: Taskwarrior.todayTasks },
                            { title: Translation.tr("General"), icon: "checklist", tasks: Taskwarrior.generalTasks }
                        ];
                    const hasSpine = !finishedMode && !shownProject && !shownRepeating && !pickingDepends;
                    sections.forEach(section => {
                        const tasks = section.tasks.filter(task => (!q
                            || normalize(task.description).indexOf(q) !== -1
                            || normalize(task.project).indexOf(q) !== -1
                            || (pickingDepends && task.id !== undefined && String(task.id) === q))
                            && !(pickingDepends && task.uuid === editUuid));
                        if (tasks.length === 0)
                            return;
                        result.push({ type: "header", title: section.title, icon: section.icon, count: tasks.length, chores: Boolean(section.chores) });
                        tasks.forEach((task, i) => {
                            const u = Number(task.urgency) || 0;
                            const prevU = i > 0 ? (Number(tasks[i - 1].urgency) || 0) : null;
                            const nextU = i + 1 < tasks.length ? (Number(tasks[i + 1].urgency) || 0) : null;
                            result.push({
                                type: "task",
                                task: task,
                                chore: section.chores ? shownChores.find(chore => chore.task === task) : null,
                                hasSpine: hasSpine,
                                spineFirst: i === 0,
                                spineLast: i === tasks.length - 1,
                                cliffAbove: hasSpine && prevU !== null && urgencyIsCliff(prevU, u),
                                cliffBelow: hasSpine && nextU !== null && urgencyIsCliff(u, nextU),
                                prevUrgency: prevU,
                                nextUrgency: nextU
                            });
                        });
                    });
                    return result;
                }

                function toggleFinishedMode() {
                    leaveForm();
                    finishedMode = !finishedMode;
                    if (finishedMode)
                        urgencyLens = false;
                    startOver();
                    if (finishedMode)
                        Taskwarrior.refreshCompleted();
                }

                // After the menu shows something else: the cursor goes to the first task, or stays on the one given
                function startOver(uuid) {
                    searching = false;
                    searchQuery = "";
                    selectedUuid = uuid || "";
                    selectedPosition = 0;
                    keptOffset = NaN;
                    if (uuid && taskRows.some(row => row.task.uuid === uuid))
                        selectTask(uuid);
                    else
                        reconcileSelection();
                }

                function toggleRepeating() {
                    picking = false;
                    repeating = !shownRepeating;
                    finishedMode = false;
                    if (repeating)
                        urgencyLens = false;
                    startOver();
                }

                function openProject(name, uuid) {
                    picking = false;
                    finishedMode = false;
                    repeating = false;
                    project = name;
                    startOver(uuid);
                }

                // Projects with open tasks, each followed by its sub-projects: { name, parent, count, due, late }
                function listProjects() {
                    const tasks = Taskwarrior.chores.map(chore => chore.task).concat(onceTasks).filter(task => task.project);
                    const names = new Set();
                    tasks.forEach(task => {
                        for (let name = task.project; name; name = name.slice(0, Math.max(0, name.lastIndexOf("."))))
                            names.add(name);
                    });
                    const key = name => name.toLowerCase().split(".").join("\u0001"); // "home.garden" comes before "home-office"
                    return Array.from(names).sort((a, b) => key(a) < key(b) ? -1 : 1).map(name => {
                        const own = tasks.filter(task => TaskText.belongsTo(task, name)).sort(Taskwarrior.compareDue);
                        return { name: name, parent: name.split(".").slice(0, -1).join("."), count: own.length, due: own[0].due || "", late: Boolean(own[0].isOverdue) };
                    });
                }

                // Names that begin with the text come before those where a later part does
                function matchProjects(text) {
                    const names = projectEntries.map(entry => entry.name);
                    const typed = text.toLowerCase();
                    const starts = names.filter(name => name.toLowerCase().startsWith(typed));
                    return starts.concat(names.filter(name => !starts.includes(name) && name.toLowerCase().includes("." + typed)));
                }

                function startPicking() {
                    pickReturn = selectedUuid;
                    const current = shownProject || selectedTask?.project || "";
                    searching = false;
                    searchQuery = "";
                    pickText = "";
                    picking = true;
                    pickIndex = Math.max(0, pickMatches.indexOf(current));
                    startOver();
                }

                function typeProject(text) {
                    const before = pickText;
                    pickText = text;
                    pickIndex = 0;
                    if (!text || !before)
                        startOver();
                }

                function handlePickKey(event) {
                    const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    const forward = event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !shift) || (ctrl && event.key === Qt.Key_N) || (shift && event.key === Qt.Key_J);
                    const backward = event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && shift)
                        || (ctrl && event.key === Qt.Key_P) || (shift && event.key === Qt.Key_K);
                    if (event.key === Qt.Key_Escape || (ctrl && event.key === Qt.Key_C) || (event.key === Qt.Key_Backspace && !pickText)) {
                        picking = false;
                        startOver(pickReturn);
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (pickMatch)
                            openProject(pickMatch);
                    } else if (forward || backward) {
                        const count = pickMatches.length;
                        if (count > 0)
                            pickIndex = (pickIndex + (forward ? 1 : count - 1)) % count;
                    } else if (event.key === Qt.Key_Backspace) {
                        typeProject(ctrl ? "" : pickText.slice(0, -1));
                    } else if (ctrl && event.key === Qt.Key_U) {
                        typeProject("");
                    } else if (!ctrl && shift && event.key === Qt.Key_R) {
                        toggleRepeating();
                    } else if (event.text === ".") {
                        // Completes the name and goes on to its sub-projects
                        if (projectEntries.some(entry => entry.parent === pickMatch))
                            typeProject(pickMatch + ".");
                    } else if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) && event.text && !/[\x00-\x20\x7f\/]/.test(event.text)) {
                        typeProject(pickText + event.text);
                    }
                }

                function startSearching() {
                    searching = true;
                }

                function handleSearchKey(event) {
                    const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    const altOrMeta = Boolean(event.modifiers & (Qt.AltModifier | Qt.MetaModifier));
                    if (event.key === Qt.Key_Escape || (ctrl && event.key === Qt.Key_C)) {
                        searching = false;
                        searchQuery = "";
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        searching = false;
                    } else if (ctrl && event.key === Qt.Key_U) {
                        searchQuery = "";
                    } else if (event.key === Qt.Key_Backspace) {
                        if (!searchQuery)
                            searching = false;
                        else
                            searchQuery = ctrl ? "" : searchQuery.slice(0, -1);
                    } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !shift) || (ctrl && event.key === Qt.Key_N)) {
                        moveSelection(1);
                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (shift && event.key === Qt.Key_Tab)
                        || (ctrl && event.key === Qt.Key_P)) {
                        moveSelection(-1);
                    } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f]/.test(event.text)) {
                        searchQuery += normalize(event.text);
                    }
                }

                // Keeps the row in the middle two thirds of the list, as far as the list's ends allow,
                // so that the rows and section titles around it stay in view.
                function rowIndex(uuid) {
                    return listRows.findIndex(row => row.type === "task" && row.task.uuid === uuid);
                }

                function revealRow(index) {
                    if (index < 0)
                        return;
                    if (!isNaN(keptOffset)) {
                        // New rows put the list back to its top; return to the old place without a visible jump
                        taskList.animateScroll = false;
                        taskList.positionViewAtIndex(index, ListView.Beginning);
                        taskList.contentY -= keptOffset;
                        taskList.returnToBounds();
                        taskList.animateScroll = true;
                        keptOffset = NaN;
                    }
                    const row = taskList.itemAtIndex(index);
                    if (!row) {
                        taskList.positionViewAtIndex(index, ListView.Center);
                        return;
                    }
                    const margin = taskList.height / 6;
                    const lowest = taskList.originY + Math.max(0, taskList.contentHeight - taskList.height);
                    let target = Math.max(taskList.scrollTargetY, row.y + row.height + margin - taskList.height);
                    target = Math.min(target, row.y - margin);
                    target = Math.max(taskList.originY, Math.min(target, lowest));
                    if (Math.abs(target - taskList.scrollTargetY) < 1)
                        return;
                    taskList.scrollTargetY = target;
                    taskList.contentY = target;
                }

                function selectTask(uuid, byPointer) {
                    selectedUuid = uuid;
                    selectedPosition = Math.max(0, taskRows.findIndex(row => row.task.uuid === uuid));
                    selectedTaskStarted = Boolean(taskRows[selectedPosition]?.task.start);
                    selectedTaskDue = String(taskRows[selectedPosition]?.task.due || "");
                    const index = rowIndex(uuid);
                    taskList.currentIndex = index;
                    if (index < 0)
                        return;
                    // A clicked row must not move away from under the pointer
                    if (byPointer)
                        taskList.positionViewAtIndex(index, ListView.Contain);
                    else
                        revealRow(dayTask ? rowIndex(dayTask.uuid) : index);
                }

                function reconcileSelection() {
                    checkLanding();
                    if (formMode === "edit" && !pickingDepends) {
                        // The edited task keeps the cursor wherever it goes. It is gone after "wait" or a deletion elsewhere.
                        if (!formTask) {
                            leaveForm();
                        } else if (taskRows.some(row => row.task.uuid === editUuid)) {
                            selectTask(editUuid);
                            return;
                        }
                    }
                    if (taskRows.length === 0) {
                        selectedUuid = "";
                        taskList.currentIndex = -1;
                        return;
                    }
                    const matching = taskRows.find(row => row.task.uuid === selectedUuid);
                    // Starting, stopping, or pushing back moves tasks between sections/positions; keep the cursor's row.
                    const startStateChanged = matching && Boolean(matching.task.start) !== selectedTaskStarted;
                    const dueChanged = matching && String(matching.task.due || "") !== selectedTaskDue;
                    selectTask(matching && !startStateChanged && !dueChanged ? selectedUuid
                        : taskRows[Math.min(selectedPosition, taskRows.length - 1)].task.uuid);
                }

                function moveSelection(delta) {
                    if (taskRows.length === 0)
                        return;
                    const index = taskRows.findIndex(row => row.task.uuid === selectedUuid);
                    const next = index < 0 ? (delta > 0 ? 0 : taskRows.length - 1)
                        : (index + delta + taskRows.length) % taskRows.length;
                    selectTask(taskRows[next].task.uuid);
                    if (formMode === "edit" && !pickingDepends)
                        editUuid = selectedUuid;
                }

                function selectDay(day) {
                    if (dateFields.includes(field) || field === "postpone") {
                        input = Qt.formatDate(day, "yyyy-MM-dd");
                        inputEdited(input);
                        return;
                    }
                    if (formMode)
                        return;
                    if (calendarDay) {
                        goToDay(day);
                        return;
                    }
                    const due = taskRows.filter(row => taskCalendar.sameDay(taskDate(row.task), day));
                    if (due.length > 0) // Another click goes on to the day's next task
                        selectTask(due[(due.findIndex(row => row.task.uuid === selectedUuid) + 1) % due.length].task.uuid);
                }

                // The task's day in the calendar, or null
                function taskDate(task) {
                    const date = task ? Taskwarrior.parseTaskDate(finishedMode ? task.end || task.modified : task.due) : null;
                    return TaskText.isValid(date) ? date : null;
                }

                function enterCalendar() {
                    const today = Taskwarrior.now;
                    goToDay(taskDate(selectedTask) || taskCalendar.nextDay(taskCalendar.addDays(today, -1), 1) || taskCalendar.nextDay(today, -1) || today);
                    const index = dayTasks.findIndex(task => task.uuid === selectedUuid);
                    if (index >= 0)
                        highlightTask(index);
                }

                function leaveCalendar() {
                    calendarDay = null;
                    dayUuid = "";
                    dayPosition = 0;
                }

                function goToDay(date, keepColumn) {
                    calendarDay = TaskText.day(date);
                    if (!keepColumn)
                        calendarColumn = taskCalendar.column(date);
                    highlightTask(0);
                }

                function highlightTask(index) {
                    dayPosition = index;
                    dayUuid = dayTasks[index]?.uuid ?? "";
                    revealRow(rowIndex(dayUuid));
                }

                // Keys that change tasks do nothing here: the list's cursor is not what one looks at
                function handleCalendarKey(event) {
                    const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    const plain = !(event.modifiers & (Qt.ControlModifier | Qt.ShiftModifier | Qt.AltModifier | Qt.MetaModifier));
                    const days = { [Qt.Key_H]: -1, [Qt.Key_Left]: -1, [Qt.Key_L]: 1, [Qt.Key_Right]: 1 }[event.key];
                    const weeks = { [Qt.Key_J]: 1, [Qt.Key_Down]: 1, [Qt.Key_K]: -1, [Qt.Key_Up]: -1 }[event.key];
                    if (event.key === Qt.Key_Escape || (event.key === Qt.Key_C && (plain || ctrl))) {
                        leaveCalendar();
                        revealRow(rowIndex(selectedUuid));
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        const uuid = dayTask?.uuid;
                        if (uuid) {
                            leaveCalendar();
                            selectTask(uuid);
                        }
                    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                        const count = dayTasks.length;
                        const back = shift || event.key === Qt.Key_Backtab;
                        if (count > 1)
                            highlightTask((dayTasks.indexOf(dayTask) + (back ? count - 1 : 1)) % count);
                    } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
                        const direction = event.key === Qt.Key_PageDown ? 1 : -1;
                        if (ctrl)
                            (dayTasks.length > 1 ? taskDay : taskDetails).scrollBy(100 * direction);
                        else
                            taskCalendar.showMonth(direction);
                    } else if (plain && (days || weeks)) {
                        const day = days ? taskCalendar.nextDay(calendarDay, days) : taskCalendar.nextWeek(calendarDay, calendarColumn, weeks);
                        if (day)
                            goToDay(day, !days);
                    }
                }

                function clickTask(task) {
                    landed = null;
                    if (picking)
                        openProject(pickMatch);
                    searching = false;
                    leaveForm();
                    leaveCalendar();
                    selectTask(task.uuid, true);
                }

                function actOnSelected(complete) {
                    const row = taskRows.find(row => row.task.uuid === selectedUuid);
                    if (!row || row.chore?.locked)
                        return;
                    if (row.chore && complete) {
                        Taskwarrior.completeChore(row.chore);
                        return;
                    }
                    if (finishedMode) {
                        if (complete)
                            Taskwarrior.restoreTask(selectedUuid);
                        return;
                    }
                    complete ? Taskwarrior.completeTask(selectedUuid) : Taskwarrior.toggleStartTask(row.task);
                }

                // While the form waits for a letter
                function handleFormKey(event) {
                    const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    const isEnter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
                    if (event.key === Qt.Key_Escape || (ctrl && event.key === Qt.Key_C)) {
                        leaveForm();
                    } else if (formMode === "new" && isEnter) {
                        submitNew(shift);
                    } else if (isEnter || event.key === Qt.Key_Space) {
                        formMode === "new" ? openField("description") : leaveForm();
                    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Down || (!ctrl && event.key === Qt.Key_J)) {
                        formMode === "new" ? openField("description") : moveSelection(1);
                    } else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Up || (!ctrl && event.key === Qt.Key_K)) {
                        formMode === "new" ? openField("description") : moveSelection(-1);
                    } else if (!ctrl && shift && event.key === Qt.Key_U) {
                        if (formMode === "edit")
                            Taskwarrior.undoLastAction();
                    } else if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                        // By key, not text: with Caps Lock the letters stay the same
                        const letter = event.key >= Qt.Key_A && event.key <= Qt.Key_Z ? String.fromCharCode(event.key) : "";
                        const def = formFields.find(def => letter && def.label[0] === (shift ? letter : letter.toLowerCase()));
                        if (def)
                            openField(def.name);
                    }
                }

                // Sees the keys before the field's text input; the ones it leaves alone are written there
                function handleFieldKey(event) {
                    const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    const isNewName = formMode === "new" && field === "description";
                    const forward = event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !shift) || (ctrl && event.key === Qt.Key_N);
                    const backward = event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && shift)
                        || (ctrl && event.key === Qt.Key_P);
                    event.accepted = true;
                    if (event.key === Qt.Key_Escape || (ctrl && event.key === Qt.Key_C)) {
                        if (formMode && (ctrl || isNewName))
                            leaveForm();
                        else
                            closeField();
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (isNewName) {
                            draft = Object.assign({}, draft, { description: input.trim() });
                            submitNew(shift);
                        } else {
                            saveField();
                        }
                    } else if (ctrl && event.key === Qt.Key_U) {
                        inputEdited("");
                        cleared = true;
                    } else if (field === "priority") {
                        const letter = event.text.toUpperCase();
                        if (letter && "HML".includes(letter))
                            setField("priority", letter);
                        else if (letter === "N" || event.key === Qt.Key_Backspace)
                            setField("priority", "");
                    } else if (field === "project" && (forward || backward)) {
                        const count = projectMatches.length;
                        if (count > 0)
                            projectIndex = projectIndex < 0 ? (forward ? (input && count > 1 ? 1 : 0) : count - 1)
                                : (projectIndex + (forward ? 1 : count - 1)) % count;
                    } else if (field === "project" && event.key === Qt.Key_Space) {
                        saveField();
                    } else if (field === "depends" && (forward || (shift && event.key === Qt.Key_J))) {
                        moveSelection(1);
                    } else if (field === "depends" && (backward || (shift && event.key === Qt.Key_K))) {
                        moveSelection(-1);
                    } else if (field === "depends" && event.key === Qt.Key_Space) {
                        if (selectedTask) {
                            toggleDepends(selectedTask);
                            inputEdited("");
                        }
                    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                        if (isNewName)
                            setField("description", input.trim());
                        else
                            saveField();
                    } else {
                        event.accepted = false;
                    }
                }

                Keys.onPressed: event => {
                    const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    const altOrMeta = Boolean(event.modifiers & (Qt.AltModifier | Qt.MetaModifier));
                    const plain = !ctrl && !shift && !altOrMeta;
                    if (![Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_CapsLock].includes(event.key))
                        landed = null;
                    if (field) {
                        handleFieldKey(event);
                        event.accepted = true;
                        return;
                    }
                    if (formMode) {
                        handleFormKey(event);
                        event.accepted = true;
                        return;
                    }
                    if (picking) {
                        handlePickKey(event);
                        event.accepted = true;
                        return;
                    }
                    if (calendarDay) {
                        handleCalendarKey(event);
                        event.accepted = true;
                        return;
                    }
                    if (searching) {
                        handleSearchKey(event);
                        event.accepted = true;
                        return;
                    }
                    if (event.key === Qt.Key_Escape) {
                        if (searchQuery)
                            searchQuery = "";
                        else if (urgencyLens)
                            urgencyLens = false;
                        else if (finishedMode)
                            toggleFinishedMode();
                        else if (repeating)
                            toggleRepeating();
                        else if (project)
                            openProject("", selectedUuid);
                        else
                            GlobalStates.clockPopupOpen = false;
                    } else if (ctrl && event.key === Qt.Key_U) {
                        searchQuery = "";
                    } else if (!ctrl && !altOrMeta && event.text === "/") {
                        startSearching();
                    } else if (event.key === Qt.Key_Backspace && !searchQuery && shownProject) {
                        openProject(project.split(".").slice(0, -1).join("."), selectedUuid);
                    } else if (event.key === Qt.Key_Backspace && searchQuery) {
                        searchQuery = ctrl ? "" : searchQuery.slice(0, -1);
                    } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !shift)
                        || (ctrl && event.key === Qt.Key_N) || (plain && event.key === Qt.Key_J)) {
                        moveSelection(1);
                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (shift && event.key === Qt.Key_Tab)
                        || (ctrl && event.key === Qt.Key_P) || (plain && event.key === Qt.Key_K)) {
                        moveSelection(-1);
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        actOnSelected(true);
                    } else if (plain && event.key === Qt.Key_S) {
                        if (!finishedMode)
                            actOnSelected(false);
                    } else if (plain && event.key === Qt.Key_B) {
                        startPostpone();
                    } else if (plain && event.key === Qt.Key_P) {
                        startPicking();
                    } else if (plain && event.key === Qt.Key_T) {
                        if (!finishedMode)
                            startNew();
                    } else if (plain && event.key === Qt.Key_C) {
                        enterCalendar();
                    } else if (plain && event.key === Qt.Key_R) {
                        toggleRepeating();
                    } else if (plain && event.key === Qt.Key_F) {
                        toggleFinishedMode();
                    } else if (plain && event.key === Qt.Key_G) {
                        if (!finishedMode && !shownRepeating)
                            urgencyLens = !urgencyLens;
                    } else if (plain && event.key === Qt.Key_U) {
                        Taskwarrior.undoLastAction();
                    } else if (event.key === Qt.Key_Space) {
                        startEdit();
                    } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
                        if (ctrl)
                            taskDetails.scrollBy(event.key === Qt.Key_PageDown ? 100 : -100);
                        else
                            taskCalendar.showMonth(event.key === Qt.Key_PageDown ? 1 : -1);
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                ColumnLayout {
                    anchors { fill: parent; margins: 10 }
                    spacing: 9

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 46
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colMenuSection

                        SectionTint {
                            visible: Boolean(controller.shownProject)
                            radius: parent.radius
                            accent: TaskText.projectColor(controller.shownProject)
                            fromLeft: true
                            reach: width * 0.65
                        }
                        RowLayout {
                            anchors { fill: parent; leftMargin: 14; rightMargin: 9 }
                            spacing: 11
                            ProjectIcon {
                                visible: !controller.listingProjects && Boolean(controller.shownProject)
                                project: controller.shownProject
                            }
                            MaterialSymbol {
                                visible: controller.listingProjects || !controller.shownProject
                                text: controller.picking ? "folder" : controller.finishedMode ? "task_alt" : controller.shownRepeating ? "event_repeat" : "checklist"
                                iconSize: 21
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                visible: !controller.picking
                                Layout.maximumWidth: 210
                                text: controller.shownProject || (controller.finishedMode ? Translation.tr("Finished")
                                    : controller.shownRepeating ? Translation.tr("Repeating") : Translation.tr("Tasks"))
                                textFormat: Text.PlainText
                                elide: Text.ElideMiddle
                                font.pixelSize: Appearance.font.pixelSize.large
                                font.weight: Font.Bold
                                color: controller.shownProject ? TaskText.projectColor(controller.shownProject) : Appearance.colors.colOnLayer0
                            }
                            Row { // The project being typed, the rest of its name, and what else matches
                                visible: controller.picking
                                StyledText {
                                    text: controller.pickText
                                    textFormat: Text.PlainText
                                    font.pixelSize: Appearance.font.pixelSize.large
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colPrimary
                                }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 1.5
                                    height: 17
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    readonly property bool completes: controller.pickMatch.toLowerCase().startsWith(controller.pickText.toLowerCase())
                                    text: !controller.pickText ? Translation.tr("Project")
                                        : completes ? controller.pickMatch.slice(controller.pickText.length) : "  " + controller.pickMatch
                                    textFormat: Text.PlainText
                                    font.pixelSize: Appearance.font.pixelSize.large
                                    color: Appearance.colors.colSubtext
                                }
                            }
                            Repeater {
                                model: controller.picking && controller.pickText ? controller.pickMatches.map((name, i) => ({ name: name, order: i }))
                                    .filter(match => match.order !== controller.pickIndex).slice(0, 2) : []
                                delegate: Row {
                                    id: match
                                    required property var modelData
                                    readonly property string name: match.modelData.name
                                    readonly property int start: match.name.toLowerCase().startsWith(controller.pickText.toLowerCase()) ? 0
                                        : match.name.toLowerCase().indexOf("." + controller.pickText.toLowerCase()) + 1
                                    readonly property int end: match.start + controller.pickText.length
                                    Layout.leftMargin: 5
                                    spacing: 7
                                    ProjectIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        project: match.name
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, 150)
                                        text: StringUtils.escapeHtml(match.name.slice(0, match.start)) + `<font color="${Appearance.colors.colPrimary}"><u>${StringUtils.escapeHtml(match.name.slice(match.start, match.end))}</u></font>`
                                            + StringUtils.escapeHtml(match.name.slice(match.end))
                                        textFormat: Text.StyledText
                                        elide: Text.ElideRight
                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }
                            StyledText {
                                visible: controller.searching || Boolean(controller.searchQuery)
                                Layout.maximumWidth: 260
                                text: "/" + controller.searchQuery + (controller.searching ? "▏" : "")
                                textFormat: Text.PlainText
                                elide: Text.ElideLeft
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                visible: !controller.picking
                                readonly property int total: controller.shownProject || controller.shownRepeating ? controller.shownChores.length + controller.shownOnce.length
                                    : controller.finishedMode ? Taskwarrior.completedTasks.length
                                    : Taskwarrior.activeTasks.length + Taskwarrior.todayTasks.length + Taskwarrior.generalTasks.length
                                text: controller.searchQuery ? Translation.tr("%1 of %2").arg(controller.taskRows.length).arg(total)
                                    : controller.finishedMode && total > 0 ? Translation.tr("the last %1").arg(total) : total
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                color: Appearance.colors.colSubtext
                            }
                            Row { // What else the menu can show
                                visible: viewHintsRepeater.count > 0
                                Layout.leftMargin: 2
                                spacing: 2
                                Repeater {
                                    id: viewHintsRepeater
                                    model: controller.viewHints()
                                    delegate: Rectangle {
                                        id: hintButton
                                        required property var modelData
                                        readonly property bool active: Boolean(hintButton.modelData[3])
                                        implicitWidth: hintContent.implicitWidth + (hintButton.active ? 14 : 10)
                                        implicitHeight: 24
                                        radius: Appearance.rounding.verysmall
                                        color: hintButton.active
                                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, hintMouse.containsMouse ? 0.76 : 0.84)
                                            : hintMouse.pressed ? Appearance.colors.colLayer1Active
                                            : hintMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                                        border.width: hintButton.active ? 1 : 0
                                        border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, hintMouse.containsMouse ? 0.25 : 0.45)

                                        Behavior on color {
                                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                        }

                                        KeyHint {
                                            id: hintContent
                                            anchors.centerIn: parent
                                            shift: hintButton.modelData[0].startsWith("⇧")
                                            key: hintButton.modelData[0].replace("⇧", "")
                                            label: hintButton.modelData[1]
                                            keyColor: hintButton.active ? Appearance.colors.colPrimary
                                                : hintMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colOnSurfaceVariant
                                            labelColor: hintButton.active || hintMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                                            opacity: hintButton.active || hintMouse.containsMouse ? 1 : 0.85
                                        }
                                        MouseArea {
                                            id: hintMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                controller.triggerViewHint(hintButton.modelData[2]);
                                                controller.forceActiveFocus();
                                            }
                                        }
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            StyledText {
                                text: Qt.formatDate(DateTime.clock.date, "ddd, d MMM")
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                text: DateTime.time
                                color: Appearance.colors.colPrimary
                            }
                            Rectangle {
                                implicitWidth: 30
                                implicitHeight: 30
                                radius: Appearance.rounding.verysmall
                                opacity: !Taskwarrior.loading ? 1 : 0.4
                                color: refreshMouse.pressed ? Appearance.colors.colLayer1Active
                                    : refreshMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                                MaterialSymbol {
                                    id: refreshIcon
                                    anchors.centerIn: parent
                                    text: Taskwarrior.syncing ? "sync" : "refresh"
                                    iconSize: 19
                                    color: Appearance.colors.colPrimary
                                    NumberAnimation on rotation {
                                        from: 0; to: 360; duration: 1400; loops: Animation.Infinite
                                        running: Taskwarrior.syncing
                                        onStopped: refreshIcon.rotation = 0
                                    }
                                }
                                MouseArea {
                                    id: refreshMouse
                                    anchors.fill: parent
                                    enabled: !Taskwarrior.loading
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Taskwarrior.refresh();
                                        Taskwarrior.refreshCompleted();
                                    }
                                }
                            }
                        }
                    }

                    StyledText {
                        id: loadError
                        Layout.fillWidth: true
                        Layout.leftMargin: 14
                        Layout.rightMargin: 14
                        visible: Boolean(Taskwarrior.error)
                        text: Taskwarrior.error
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        color: Appearance.colors.colError
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }

                    ClockTimeline {
                        id: timeline
                        objectName: "clockTimeline"
                        visible: controller.overview
                        Layout.fillWidth: true
                        // All lines if the rest keeps enough room; a search does not change the height
                        Layout.preferredHeight: Math.min(timeline.heightFor(controller.shownChores.length),
                            controller.height - 129 - (loadError.visible ? loadError.height + 9 : 0) - (controller.formMode ? 372 : taskDetails.wide ? 217 : 240))
                        controller: controller
                        rows: controller.overview ? controller.rows.filter(row => row.chore) : []
                        showProjects: controller.shownRepeating
                    }

                    RowLayout {
                        id: body
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 9

                        ClockProjectList {
                            objectName: "clockProjectList"
                            visible: controller.listingProjects
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            controller: controller
                        }
                        Rectangle {
                            visible: !controller.listingProjects && !taskDetails.wide
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colMenuSection

                            Item {
                                id: urgencyAxis
                                objectName: "clockUrgencyAxis"
                                visible: controller.urgencyLensActive && controller.listRows.length > 0 && controller.rawMaxUrgency > 0
                                anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 5; rightMargin: 5; topMargin: 4 }
                                height: 22

                                Row {
                                    id: urgencyAxisTitle
                                    anchors { left: parent.left; leftMargin: 9; verticalCenter: parent.verticalCenter }
                                    spacing: 5
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "equalizer"
                                        iconSize: 14
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Translation.tr("Urgency")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer0
                                    }
                                }
                                Repeater {
                                    model: urgencyAxis.visible ? controller.urgencyTicks : []
                                    delegate: StyledText {
                                        required property var modelData
                                        y: Math.round((urgencyAxis.height - height) / 2)
                                        x: Math.round((modelData / controller.urgencyAxisMax) * urgencyAxis.width) - width / 2
                                        visible: x > urgencyAxisTitle.x + urgencyAxisTitle.width + 12 && x + width < urgencyAxisMaxLabel.x - 10
                                        text: String(modelData)
                                        font.family: Appearance.font.family.numbers
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                                StyledText {
                                    id: urgencyAxisMaxLabel
                                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                    text: controller.rawMaxUrgency.toFixed(1)
                                    font.family: Appearance.font.family.numbers
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: controller.urgencyColor(controller.rawMaxUrgency)
                                }
                            }

                            Item {
                                id: urgencyGrid
                                visible: urgencyAxis.visible
                                z: 0
                                anchors { top: urgencyAxis.bottom; bottom: parent.bottom; left: taskList.left; right: taskList.right; bottomMargin: 5 }
                                Repeater {
                                    model: urgencyAxis.visible ? controller.urgencyTicks : []
                                    delegate: Rectangle {
                                        required property var modelData
                                        x: Math.round((modelData / controller.urgencyAxisMax) * urgencyGrid.width)
                                        width: 1
                                        height: urgencyGrid.height
                                        color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.88)
                                    }
                                }
                            }

                            StyledListView {
                                id: taskList
                                objectName: "clockTaskList"
                                z: 1
                                anchors { fill: parent; margins: 5; topMargin: urgencyAxis.visible ? 28 : 4 }
                                clip: true
                                focus: false
                                keyNavigationEnabled: false
                                animateAppearance: false
                                animateRemove: false
                                spacing: 0
                                Component.onCompleted: model = controller.listRows
                                delegate: Loader {
                                    id: rowLoader
                                    required property var modelData
                                    width: taskList.width
                                    sourceComponent: modelData.type === "task" ? taskComponent : headerComponent

                                    Component {
                                        id: taskComponent
                                        ClockTaskItem {
                                            task: rowLoader.modelData.task
                                            readonly property var chore: rowLoader.modelData.chore ?? null
                                            dueText: chore ? TaskText.roundText(chore.due)
                                                : TaskText.shortText(controller.finishedMode ? task.end || task.modified : task.due, Boolean(controller.shownProject))
                                            shownProject: controller.pickingDepends ? "" : controller.shownProject
                                            standing: chore ? chore.state : task.start ? "started" : task.isOverdue ? "late" : "open"
                                            selected: task.uuid === (controller.calendarDay ? controller.dayTask?.uuid : controller.selectedUuid)
                                            opacity: controller.calendarDay && !ofDay ? 0.4 : 1
                                            ofDay: controller.dayTasks.some(other => other.uuid === task.uuid)
                                            focused: !controller.calendarDay && !controller.picking && (!controller.formMode || controller.pickingDepends)
                                            landed: controller.landed?.uuid === task.uuid
                                            dependsPickerMode: controller.pickingDepends
                                            dependsChecked: controller.pickingDepends && controller.pickedDepends.includes(task.uuid)
                                            finishedMode: controller.finishedMode
                                            searchQuery: controller.activeListQuery
                                            pendingState: Taskwarrior.pendingStates[task.uuid] || ""
                                            showUrgencySpine: Boolean(rowLoader.modelData.hasSpine)
                                            spineFirst: Boolean(rowLoader.modelData.spineFirst)
                                            spineLast: Boolean(rowLoader.modelData.spineLast)
                                            cliffAbove: Boolean(rowLoader.modelData.cliffAbove)
                                            cliffBelow: Boolean(rowLoader.modelData.cliffBelow)
                                            spineTopColor: {
                                                const own = controller.urgencySpineColor(task.urgency);
                                                if (spineFirst || cliffAbove || rowLoader.modelData.prevUrgency === null)
                                                    return own;
                                                return ColorUtils.mix(controller.urgencySpineColor(rowLoader.modelData.prevUrgency), own, 0.5);
                                            }
                                            spineBottomColor: {
                                                const own = controller.urgencySpineColor(task.urgency);
                                                if (spineLast || cliffBelow || rowLoader.modelData.nextUrgency === null)
                                                    return own;
                                                return ColorUtils.mix(own, controller.urgencySpineColor(rowLoader.modelData.nextUrgency), 0.5);
                                            }
                                            urgencyLens: controller.urgencyLensActive
                                            urgencyNorm: controller.rawMaxUrgency > 0 ? Math.max(0, Math.min(1, (Number(task.urgency) || 0) / controller.urgencyAxisMax)) : 0
                                            urgencyColor: controller.urgencyColor(task.urgency)
                                            onSelectedByPointer: {
                                                controller.landed = null;
                                                if (controller.pickingDepends) {
                                                    controller.selectTask(task.uuid, true);
                                                    controller.toggleDepends(task);
                                                    return;
                                                }
                                                controller.clickTask(task);
                                            }
                                            onCompleteRequested: controller.actOnSelected(true)
                                            onRestoreRequested: Taskwarrior.restoreTask(task.uuid)
                                            onToggleStartRequested: Taskwarrior.toggleStartTask(task)
                                        }
                                    }
                                    Component {
                                        id: headerComponent
                                        Item {
                                            implicitHeight: 28
                                            opacity: controller.calendarDay ? 0.4 : 1
                                            Row {
                                                anchors { left: parent.left; leftMargin: 9; verticalCenter: parent.verticalCenter }
                                                spacing: 7
                                                MaterialSymbol {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: rowLoader.modelData.icon
                                                    iconSize: 16
                                                    color: Appearance.colors.colPrimary
                                                }
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: rowLoader.modelData.title
                                                    font.pixelSize: Appearance.font.pixelSize.smallie
                                                    font.weight: Font.Bold
                                                    color: Appearance.colors.colPrimary
                                                }
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: rowLoader.modelData.count
                                                    font.pixelSize: Appearance.font.pixelSize.smallie
                                                    color: Appearance.colors.colSubtext
                                                }
                                            }
                                        }
                                    }
                                }
                                StyledText {
                                    anchors.centerIn: parent
                                    visible: controller.listRows.length === 0
                                    text: controller.activeListQuery ? Translation.tr("No matching tasks")
                                        : controller.shownRepeating ? Translation.tr("No repeating tasks") : Translation.tr("No tasks")
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: taskDetails.wide
                            Layout.preferredWidth: 318
                            Layout.fillHeight: true
                            spacing: 9

                            ClockTaskCalendar {
                                id: taskCalendar
                                objectName: "clockTaskCalendar"
                                visible: !controller.overview
                                Layout.fillWidth: true
                                entries: controller.taskRows.map(row => ({ date: controller.taskDate(row.task), color: TaskText.projectColor(row.task.project) }))
                                    .filter(entry => entry.date)
                                filtered: Boolean(controller.activeListQuery)
                                hasKeyboard: controller.calendarDay !== null
                                selectedDate: controller.calendarDay ? controller.calendarDay
                                    : controller.formMode === "new" ? null
                                    : controller.taskDate(controller.formTask || controller.selectedTask)
                                selectedQuiet: controller.formMode !== ""
                                targetDate: controller.calendarDay ? null : controller.typedDate ?? (controller.landed ? Taskwarrior.parseTaskDate(controller.landed.to)
                                    : controller.formMode === "new" && controller.draft.due ? new Date(controller.draft.due) : null)
                                targetColor: TaskText.projectColor(controller.landed ? controller.landed.project
                                    : controller.formMode ? controller.fieldValue("project") : controller.selectedTask?.project)
                                onDayClicked: day => controller.selectDay(day)
                                onCursorMoved: day => controller.goToDay(day)
                            }
                            ClockTaskDetails {
                                id: taskDetails
                                objectName: "clockTaskDetails"
                                visible: !controller.formMode && !controller.listingProjects && !taskDay.visible
                                wide: controller.overview && controller.shownOnce.length === 0
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                controller: controller
                            }
                            ClockProjectCard {
                                visible: controller.listingProjects
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                controller: controller
                            }
                            ClockTaskDay {
                                id: taskDay
                                objectName: "clockTaskDay"
                                visible: controller.calendarDay !== null && controller.dayTasks.length !== 1
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                controller: controller
                            }
                            ClockTaskForm {
                                visible: controller.formMode !== ""
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                controller: controller
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colMenuSection

                        Row {
                            id: hintRow
                            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                            readonly property real taken: {
                                let sum = 0;
                                for (let i = 0; i < hintRepeater.count; i++)
                                    sum += hintRepeater.itemAt(i)?.implicitWidth ?? 0;
                                return sum;
                            }
                            // Spread over the width, but a few hints stay together
                            spacing: Math.max(8, Math.min(44, (parent.width - 28 - hintRow.taken) / Math.max(1, hintRepeater.count - 1)))
                            Repeater {
                                id: hintRepeater
                                model: controller.keyHints()
                                delegate: KeyHint {
                                    required property var modelData
                                    shift: modelData[0].startsWith("⇧")
                                    key: modelData[0].replace("⇧", "")
                                    label: modelData[1]
                                }
                            }
                        }
                    }
                }

                // "⇧" stands for the shift arrow
                function triggerViewHint(action) {
                    landed = null;
                    if (action === "search")
                        startSearching();
                    else if (action === "project")
                        startPicking();
                    else if (action === "repeating")
                        toggleRepeating();
                    else if (action === "calendar")
                        enterCalendar();
                    else if (action === "finished")
                        toggleFinishedMode();
                    else if (action === "urgency" && !finishedMode && !shownRepeating)
                        urgencyLens = !urgencyLens;
                }

                function viewHints() {
                    if (picking || searching || searchQuery || formMode || field || calendarDay || width < 740)
                        return [];
                    if (shownProject)
                        return [
                            ["/", Translation.tr("Search"), "search", false],
                            ["c", Translation.tr("Calendar"), "calendar", false]
                        ];
                    return [
                        ["/", Translation.tr("Search"), "search", false],
                        ["p", Translation.tr("Project"), "project", false],
                        ["r", Translation.tr("Repeating"), "repeating", shownRepeating],
                        ["c", Translation.tr("Calendar"), "calendar", false],
                        ["f", Translation.tr("Finished"), "finished", finishedMode],
                        ...(!finishedMode && !shownRepeating && width >= 820
                            ? [["g", Translation.tr("Urgency"), "urgency", urgencyLensActive]] : [])
                    ];
                }

                function keyHints() {
                    const undo = Taskwarrior.canUndo ? [[formMode ? "⇧U" : "u", Translation.tr("Undo")]] : [];
                    const cancel = ["Esc", Translation.tr("Cancel")];
                    if (field === "postpone")
                        return [["d w h", Translation.tr("Push back at once")], ["Enter", Translation.tr("Use the date")], cancel];
                    if (formMode === "new" && field === "description")
                        return [["Enter", Translation.tr("Add")], ["⇧Enter", Translation.tr("Add another")], ["Tab", Translation.tr("Other fields")], cancel];
                    if (field === "priority")
                        return [["H", Translation.tr("High")], ["M", Translation.tr("Medium")], ["L", Translation.tr("Low")], ["N", Translation.tr("None")], cancel];
                    if (field === "project")
                        return [["Tab", Translation.tr("Next project")], ["Enter", Translation.tr("Save")], ["Ctrl+U", Translation.tr("Clear")], cancel];
                    if (field === "depends")
                        return [["↑↓", Translation.tr("Move")], ["Space", Translation.tr("Mark")], ["Enter", Translation.tr("Save")], cancel];
                    if (field)
                        return [["Enter", Translation.tr("Save")], ["Ctrl+U", Translation.tr("Clear")], cancel];
                    if (formMode === "new")
                        return [[Translation.tr("Letter"), Translation.tr("Change")], ["Enter", Translation.tr("Add")], ["⇧Enter", Translation.tr("Add another")], cancel];
                    if (formMode)
                        return [[Translation.tr("Letter"), Translation.tr("Change")], ["↑↓", Translation.tr("Other task")], ...undo, ["Esc", Translation.tr("Back")]];
                    if (listingProjects)
                        return [[Translation.tr("Letter"), Translation.tr("Find")], ["↑↓", Translation.tr("Other project")], ["Enter", Translation.tr("Open")], ["Esc", Translation.tr("Back")]];
                    if (picking)
                        return [["Enter", Translation.tr("Open")], ...(pickMatches.length > 1 ? [["Tab", Translation.tr("Next match")]] : []),
                            ...(projectEntries.some(entry => entry.parent === pickMatch) ? [[".", Translation.tr("Sub-project")]] : []),
                            ["Ctrl+U", Translation.tr("Clear")], ["Esc", Translation.tr("Back")]];
                    if (calendarDay)
                        return [["h l", Translation.tr("Day")], ["j k", Translation.tr("Week")], ["PgUp PgDn", Translation.tr("Month")],
                            ...(dayTasks.length > 1 ? [["Tab", Translation.tr("Next task")]] : []),
                            ...(dayTasks.length > 0 ? [["Enter", Translation.tr("Show in list")]] : []), ["Esc", Translation.tr("Back")]];
                    if (searching)
                        return [["↑↓", Translation.tr("Move")], ["Enter", Translation.tr("Filter")], ["Ctrl+U", Translation.tr("Clear")], cancel];
                    const escape = ["Esc", searchQuery ? Translation.tr("Clear filter")
                        : urgencyLensActive ? Translation.tr("Hide urgency")
                        : finishedMode ? Translation.tr("Back")
                        : repeating && project ? project : repeating || project ? Translation.tr("All tasks") : Translation.tr("Close")];
                    if (finishedMode)
                        return [["Enter", Translation.tr("Restore")], ...undo, escape];
                    return [...(selectedChore?.locked ? [] : [["Enter", Translation.tr("Done")]]), ...(canChange ? [["Space", Translation.tr("Edit")]] : []),
                        ...(selectedChore?.locked ? [] : [["s", selectedTask?.start ? Translation.tr("Stop") : Translation.tr("Start")]]),
                        ...(canChange ? [["b", Translation.tr("Push back")]] : []), ["t", Translation.tr("New")], ...undo, escape];
                }
            }
        }
    }

    function open() {
        GlobalStates.clockPopupScreen = null;
        if (GlobalStates.clockPopupOpen)
            MenuFocus.raise(clockLoader.item);
        GlobalStates.clockPopupOpen = true;
    }

    function toggle() {
        if (GlobalStates.clockPopupOpen) {
            if (MenuFocus.focusIfBackground(clockLoader.item))
                return;
            GlobalStates.clockPopupOpen = false;
        } else {
            root.open();
        }
    }

    IpcHandler {
        target: "clockPopup"
        function toggle(): void { root.toggle(); }
        function open(): void { root.open(); }
        function close(): void { GlobalStates.clockPopupOpen = false; }
    }

    GlobalShortcut {
        name: "clockPopupToggle"
        description: "Toggles the clock task popup"
        onPressed: root.toggle()
    }
}
