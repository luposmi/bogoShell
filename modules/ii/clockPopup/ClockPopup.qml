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
    // Measure the complete displayed categories, independent of search, so
    // typing a filter never resizes the window or shifts its columns.
    readonly property var layoutTasks: Taskwarrior.activeTasks.concat(Taskwarrior.todayTasks, Taskwarrior.generalTasks)
    readonly property bool showTaskTags: layoutTasks.some(task => (task.tags || []).length > 0)
    readonly property int availablePopupWidth: Math.max(1, (popupScreen?.width || 1920) - Appearance.sizes.verticalBarWidth - 40)
    readonly property var measuredColumns: {
        const widths = {
            description: Math.ceil(descriptionFontMetrics.advanceWidth(Translation.tr("Task"))) + 8,
            project: Math.ceil(columnFontMetrics.advanceWidth(Translation.tr("Project"))) + 8,
            due: Math.ceil(columnFontMetrics.advanceWidth(Translation.tr("Due"))) + 8,
            tags: Math.ceil(columnFontMetrics.advanceWidth(Translation.tr("Tags"))) + 8,
            urgency: Math.ceil(columnFontMetrics.advanceWidth(Translation.tr("Urgency"))) + 8
        };
        layoutTasks.forEach(task => {
            widths.description = Math.max(widths.description, Math.ceil(descriptionFontMetrics.advanceWidth(task.description || "")) + 8);
            widths.project = Math.max(widths.project, Math.ceil(columnFontMetrics.advanceWidth(task.project || "")) + 8);
            widths.due = Math.max(widths.due, Math.ceil(columnFontMetrics.advanceWidth(dueLabel(task))) + 8);
            widths.tags = Math.max(widths.tags, Math.ceil(columnFontMetrics.advanceWidth((task.tags || []).map(tag => "#" + tag).join(" "))) + 8);
            widths.urgency = Math.max(widths.urgency, Math.ceil(columnFontMetrics.advanceWidth((Number(task.urgency) || 0).toFixed(1))) + 8);
        });
        return widths;
    }
    readonly property var taskColumns: ({
        project: Math.min(measuredColumns.project, Math.floor(availablePopupWidth * 0.25)),
        due: measuredColumns.due,
        tags: Math.min(measuredColumns.tags, Math.floor(availablePopupWidth * 0.2)),
        urgency: measuredColumns.urgency,
        actions: 46
    })
    // Outer padding (16), row padding (16), scrollbar (8), and 8px column gaps.
    readonly property int tableOverhead: 40 + 8 * (showTaskTags ? 5 : 4)
    readonly property int popupWidth: Math.min(availablePopupWidth, Math.max(400,
        measuredColumns.description + taskColumns.project + taskColumns.due
        + (showTaskTags ? taskColumns.tags : 0) + taskColumns.urgency + taskColumns.actions + tableOverhead))

    function relativeDateLabel(dateValue) {
        const dt = Taskwarrior.parseTaskDate(dateValue);
        if (isNaN(dt.getTime()))
            return "";
        const now = Taskwarrior.now;
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const targetDay = new Date(dt.getFullYear(), dt.getMonth(), dt.getDate());
        // Round local midnights to account for daylight-saving transitions.
        const days = Math.round((targetDay.getTime() - today.getTime()) / 86400000);
        if (days === 0)
            return Translation.tr("Today") + " " + Qt.formatTime(dt, "HH:mm");
        const distance = Math.abs(days);
        const duration = distance >= 30 ? Math.floor(distance / 30) + "m"
            : distance >= 7 ? Math.floor(distance / 7) + "w" : distance + "d";
        return duration + (days < 0 ? " " + Translation.tr("ago") : "");
    }

    function dueLabel(task) {
        return relativeDateLabel(task.due);
    }

    function finishedLabel(task) {
        return relativeDateLabel(task.end || task.modified);
    }

    FontMetrics {
        id: descriptionFontMetrics
        font.family: Appearance.font.family.main
        font.pixelSize: Appearance.font.pixelSize.small
        font.weight: Font.Bold
    }
    FontMetrics {
        id: columnFontMetrics
        font.family: Appearance.font.family.main
        font.pixelSize: Appearance.font.pixelSize.smaller
        font.weight: Font.Bold
    }

    Connections {
        target: GlobalStates
        function onClockPopupOpenChanged() {
            if (GlobalStates.clockPopupOpen) {
                root.initialized = true;
                root.popupScreen = GlobalStates.clockPopupScreen
                    || Quickshell.screens.find(screen => screen.name === Hyprland.focusedMonitor?.name) || null;
                Taskwarrior.refresh();
                Taskwarrior.refreshProjects();
            }
        }
    }

    LazyLoader {
        active: root.initialized || GlobalStates.clockPopupOpen
        component: PanelWindow {
            id: panelWindow
            visible: GlobalStates.clockPopupOpen
            screen: root.popupScreen
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"
            implicitWidth: root.popupWidth
            implicitHeight: Math.min(680, (screen?.height || 1200) - 40)
            WlrLayershell.namespace: "quickshell:clockPopup"
            WlrLayershell.layer: WlrLayer.Overlay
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
                if (visible) {
                    GlobalFocusGrab.addDismissable(panelWindow);
                    controller.cancelAddMode();
                    controller.cancelPostponeMode();
                    controller.finishedMode = false;
                    Taskwarrior.trackCompleted = false;
                    controller.searchQuery = "";
                    controller.selectedUuid = "";
                    controller.selectedPosition = 0;
                    controller.reconcileSelection();
                    Qt.callLater(() => controller.forceActiveFocus());
                } else {
                    controller.cancelAddMode();
                    controller.cancelPostponeMode();
                    controller.finishedMode = false;
                    Taskwarrior.trackCompleted = false;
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
                color: Appearance.colors.colMenuBackground
                border.width: 1
                border.color: Appearance.colors.colMenuBorder
                clip: true
                focus: true

                property string searchQuery: ""
                property string selectedUuid: ""
                property int selectedPosition: 0
                property bool selectedTaskStarted: false
                property string selectedTaskDue: ""
                property bool addMode: false
                property bool postponeMode: false
                property bool finishedMode: false
                property string postponeInput: ""
                property string postponeError: ""
                property var postponeTaskObj: null
                property bool addAdvanced: false
                property string addStep: "priority"
                property int addDueDayOffset: 0
                property bool addDueExplicit: false
                property string addDueDigits: ""
                property string addDueCustom: ""
                property string addPriority: ""
                property string addProjectTyped: ""
                property string addProjectMatch: ""
                property string addProjectBackup: ""
                property int addProjectIndex: 0
                property string addDescription: ""
                property var addFields: ({})
                property var addTags: []
                property var addDepends: []
                property var addDependsBackup: []
                property bool addDependsToggled: false
                property string addFieldInput: ""
                property string addErrorMessage: ""
                readonly property bool pickingDepends: addMode && addAdvanced && addStep === "depends"
                readonly property string activeListQuery: pickingDepends ? normalize(addFieldInput) : searchQuery
                readonly property var rows: buildRows()
                readonly property var taskRows: rows.filter(row => row.type === "task")
                readonly property bool showTags: root.showTaskTags
                readonly property var addProjectMatches: matchingProjects(addProjectTyped)
                readonly property var advancedFieldDefs: ({
                    "D": { name: "depends", label: Translation.tr("Depends"), isDate: false, hint: Translation.tr("Search tasks · ↑/↓ Move · Space Toggle · Enter Done") },
                    "d": { name: "due", label: Translation.tr("Due"), isDate: true, hint: Translation.tr("Duration (d, 10d, 2w) or {date} + Enter · empty clears") },
                    "e": { name: "end", label: Translation.tr("End"), isDate: true, hint: Translation.tr("Duration (d, 2w) or {date} + Enter · empty clears") },
                    "E": { name: "entry", label: Translation.tr("Entry"), isDate: true, hint: Translation.tr("Duration (d, 2w) or {date} + Enter · empty clears") },
                    "p": { name: "priority", label: Translation.tr("Priority"), isDate: false, hint: Translation.tr("h High · m Medium · l Low · n None") },
                    "P": { name: "project", label: Translation.tr("Project"), isDate: false, hint: Translation.tr("Autocomplete · Tab Next · {new} · Space/Enter Accept") },
                    "r": { name: "recur", label: Translation.tr("Recur"), isDate: false, hint: Translation.tr("Frequency (e.g. weekly, 2w, monthly) · Enter accepts · empty clears") },
                    "s": { name: "scheduled", label: Translation.tr("Scheduled"), isDate: true, hint: Translation.tr("Duration (d, 2w) or {date} + Enter · empty clears") },
                    "S": { name: "start", label: Translation.tr("Start"), isDate: true, hint: Translation.tr("Duration (d, 2w) or {now} + Enter · empty clears") },
                    "u": { name: "until", label: Translation.tr("Until"), isDate: true, hint: Translation.tr("Duration (d, 2w) or {date} + Enter · empty clears") },
                    "w": { name: "wait", label: Translation.tr("Wait"), isDate: true, hint: Translation.tr("Duration (d, 2w) or {date} + Enter · empty clears") },
                    "t": { name: "tags", label: Translation.tr("Tags"), isDate: false, hint: Translation.tr("Space-separated tags · Enter accepts · empty clears") }
                })
                readonly property var advancedLegendKeys: ["D", "d", "e", "E", "p", "P", "r", "t", "s", "S", "u", "w"]
                readonly property var advancedDateFields: ({ due: true, end: true, entry: true, scheduled: true, start: true, until: true, wait: true })
                onTaskRowsChanged: Qt.callLater(reconcileSelection)

                function normalize(value) { return String(value || "").replace(/\s+/g, "").toLowerCase(); }

                function letterForEvent(event, shift) {
                    if (event.key >= Qt.Key_A && event.key <= Qt.Key_Z) {
                        const base = String.fromCharCode(97 + (event.key - Qt.Key_A));
                        return shift ? base.toUpperCase() : base;
                    }
                    return "";
                }

                function digitForEvent(event) {
                    if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9)
                        return String(event.key - Qt.Key_0);
                    return "";
                }

                function fieldDefByName(name) {
                    for (const k in advancedFieldDefs) {
                        if (advancedFieldDefs[k].name === name)
                            return advancedFieldDefs[k];
                    }
                    return null;
                }

                function matchingProjects(prefix) {
                    const lower = String(prefix || "").toLowerCase();
                    const all = Taskwarrior.projects || [];
                    if (!lower)
                        return all;
                    return all.filter(name => name.toLowerCase().indexOf(lower) === 0);
                }

                function addDueDate() {
                    const base = Taskwarrior.now;
                    return new Date(base.getFullYear(), base.getMonth(), base.getDate() + addDueDayOffset);
                }

                function addDueLabel() {
                    if (!addAdvanced && addDueDigits.length > 0)
                        return addDueDigits + "…";
                    if (addAdvanced && !addDueExplicit)
                        return "";
                    if (addDueCustom)
                        return addDueCustom;
                    if (addDueDayOffset === 0)
                        return Translation.tr("Today");
                    if (addDueDayOffset === 1)
                        return Translation.tr("Tomorrow");
                    return Qt.formatDate(addDueDate(), "ddd, d MMM");
                }

                function addDueArg() {
                    if (addAdvanced && !addDueExplicit)
                        return "";
                    if (addDueCustom)
                        return addDueCustom;
                    if (addDueDayOffset === 0)
                        return "eod";
                    const target = addDueDate();
                    const pad = n => (n < 10 ? "0" : "") + n;
                    return target.getFullYear() + "-" + pad(target.getMonth() + 1) + "-" + pad(target.getDate()) + "T23:59:59";
                }

                function setAddField(name, value) {
                    const clean = String(value || "").trim();
                    if (name === "due") {
                        if (!clean) {
                            addDueCustom = "";
                            addDueDayOffset = 0;
                            addDueExplicit = false;
                        } else {
                            addDueCustom = clean;
                            addDueExplicit = true;
                        }
                        return;
                    }
                    if (name === "priority") {
                        const up = clean.toUpperCase();
                        addPriority = (up === "H" || up === "M" || up === "L") ? up : "";
                        return;
                    }
                    if (name === "project") {
                        addProjectMatch = clean;
                        addProjectTyped = "";
                        addProjectIndex = 0;
                        return;
                    }
                    if (name === "tags") {
                        const parts = clean ? clean.split(/\s+/) : [];
                        const seen = {};
                        const nextTags = [];
                        for (let i = 0; i < parts.length; i++) {
                            const tag = parts[i].replace(/^\++/, "");
                            if (tag && !seen[tag]) {
                                seen[tag] = true;
                                nextTags.push(tag);
                            }
                        }
                        addTags = nextTags;
                        return;
                    }
                    const next = Object.assign({}, addFields);
                    if (clean)
                        next[name] = clean;
                    else
                        delete next[name];
                    addFields = next;
                }

                function isDependsSelected(uuid) {
                    return addDepends.some(item => item.uuid === uuid);
                }

                function toggleDependsTask(task) {
                    if (!task || !task.uuid)
                        return;
                    const idx = addDepends.findIndex(item => item.uuid === task.uuid);
                    if (idx >= 0) {
                        addDepends = addDepends.slice(0, idx).concat(addDepends.slice(idx + 1));
                    } else {
                        addDepends = addDepends.concat([{
                            uuid: task.uuid,
                            id: task.id,
                            description: task.description || ""
                        }]);
                    }
                    addDependsToggled = true;
                    // Switching to picked tasks clears any legacy raw depends string
                    if (addFields.depends) {
                        const next = Object.assign({}, addFields);
                        delete next.depends;
                        addFields = next;
                    }
                }

                function addDependsTaskIfMissing(task) {
                    if (!task || !task.uuid || isDependsSelected(task.uuid))
                        return;
                    toggleDependsTask(task);
                }

                function addDependsArg() {
                    const parts = addDepends.map(item => item.uuid);
                    if (addFields.depends)
                        parts.push(addFields.depends);
                    return parts.join(",");
                }

                function isFieldSet(name) {
                    if (name === "depends")
                        return addDepends.length > 0 || Boolean(addFields.depends);
                    if (name === "due")
                        return addAdvanced ? addDueExplicit : true;
                    if (name === "priority")
                        return Boolean(addPriority);
                    if (name === "project")
                        return Boolean(addProjectMatch);
                    if (name === "tags")
                        return addTags.length > 0;
                    return Boolean(addFields[name]);
                }

                function fieldDisplayValue(name) {
                    if (name === "depends") {
                        if (addDepends.length === 1)
                            return addDepends[0].description || ("#" + addDepends[0].id);
                        if (addDepends.length > 1)
                            return addDepends.map(item => item.id ? ("#" + item.id) : item.description).join(", ");
                        return addFields.depends || "";
                    }
                    if (name === "due")
                        return addDueLabel();
                    if (name === "priority")
                        return addPriority;
                    if (name === "project")
                        return addProjectMatch;
                    if (name === "tags")
                        return addTags.length > 0 ? addTags.map(tag => "+" + tag).join(" ") : "";
                    return addFields[name] || "";
                }

                function formattedLegendWord(key, name) {
                    const rest = String(name || "").slice(1);
                    return '<font color="' + Appearance.colors.colPrimary + '"><b><u>'
                        + StringUtils.escapeHtml(key) + '</u></b></font>'
                        + StringUtils.escapeHtml(rest);
                }

                function enterAdvancedField(fieldName) {
                    if (!addAdvanced) {
                        addAdvanced = true;
                        addDueDigits = "";
                        // Do not carry the implicit Normal-mode "Today" due into Advanced mode.
                        if (!addDueExplicit) {
                            addDueCustom = "";
                            addDueDayOffset = 0;
                        }
                    }
                    addErrorMessage = "";
                    addStep = fieldName;
                    if (fieldName === "project") {
                        addProjectBackup = addProjectMatch;
                        addProjectTyped = "";
                        addProjectMatch = "";
                        addProjectIndex = 0;
                        addFieldInput = "";
                    } else if (fieldName === "depends") {
                        addDependsBackup = addDepends.slice();
                        addDependsToggled = false;
                        addFieldInput = "";
                        Qt.callLater(reconcileSelection);
                    } else if (fieldName === "tags") {
                        addFieldInput = addTags.join(" ");
                    } else {
                        addFieldInput = "";
                    }
                }

                function commitAdvancedFieldInput(fieldName, rawValue) {
                    let val = String(rawValue || "").trim();
                    if (val.length > 0 && val.charAt(0) === "{") {
                        if (val.charAt(val.length - 1) !== "}") {
                            addErrorMessage = Translation.tr("Close the custom value with }");
                            return false;
                        }
                        val = val.slice(1, -1).trim();
                    }
                    if (advancedDateFields[fieldName] && /^[hdwmy]$/.test(val))
                        val = "1" + val;
                    setAddField(fieldName, val);
                    addFieldInput = "";
                    addErrorMessage = "";
                    addStep = "options";
                    return true;
                }

                function enterAddMode() {
                    cancelPostponeMode();
                    addMode = true;
                    addAdvanced = false;
                    addStep = "priority";
                    addDueDayOffset = 0;
                    addDueExplicit = false;
                    addDueDigits = "";
                    addDueCustom = "";
                    addPriority = "";
                    addProjectTyped = "";
                    addProjectMatch = "";
                    addProjectIndex = 0;
                    addDescription = "";
                    addFields = ({});
                    addTags = [];
                    addDepends = [];
                    addDependsBackup = [];
                    addDependsToggled = false;
                    addFieldInput = "";
                    addErrorMessage = "";
                    searchQuery = "";
                    Taskwarrior.refreshProjects();
                }

                function cancelAddMode() {
                    addMode = false;
                    addAdvanced = false;
                    addStep = "priority";
                    addDueDayOffset = 0;
                    addDueExplicit = false;
                    addDueDigits = "";
                    addDueCustom = "";
                    addPriority = "";
                    addProjectTyped = "";
                    addProjectMatch = "";
                    addProjectIndex = 0;
                    addDescription = "";
                    addFields = ({});
                    addTags = [];
                    addDepends = [];
                    addDependsBackup = [];
                    addDependsToggled = false;
                    addFieldInput = "";
                    addErrorMessage = "";
                }

                function updateProjectMatch(typed) {
                    const matches = matchingProjects(typed);
                    addProjectTyped = typed;
                    addProjectIndex = 0;
                    addProjectMatch = typed.length > 0 && matches.length > 0 ? matches[0] : "";
                }

                function cycleProjectMatch(delta) {
                    const matches = matchingProjects(addProjectTyped);
                    if (matches.length === 0)
                        return;
                    if (!addProjectMatch) {
                        addProjectIndex = delta > 0 ? 0 : matches.length - 1;
                    } else {
                        const currentIdx = matches.indexOf(addProjectMatch);
                        const base = currentIdx >= 0 ? currentIdx : addProjectIndex;
                        addProjectIndex = (base + delta + matches.length) % matches.length;
                    }
                    addProjectMatch = matches[addProjectIndex];
                }

                function submitAddTask(keepAdding) {
                    const desc = addDescription.trim();
                    if (!desc) {
                        if (addAdvanced)
                            addErrorMessage = Translation.tr("Enter a description before saving");
                        return;
                    }
                    const options = Object.assign({}, addFields, {
                        depends: addDependsArg(),
                        priority: addPriority,
                        project: addProjectMatch,
                        due: addDueArg(),
                        tags: addTags
                    });
                    Taskwarrior.addTask(desc, options);
                    addErrorMessage = "";
                    if (keepAdding)
                        addDescription = "";
                    else
                        cancelAddMode();
                }

                function buildRows() {
                    const result = [];
                    const q = activeListQuery;
                    const sections = finishedMode
                        ? [{ title: Translation.tr("Finished"), icon: "task_alt", tasks: Taskwarrior.completedTasks }]
                        : [
                            { title: Translation.tr("Active"), icon: "play_circle", tasks: Taskwarrior.activeTasks },
                            { title: Translation.tr("Today"), icon: "today", tasks: Taskwarrior.todayTasks },
                            { title: Translation.tr("General"), icon: "checklist", tasks: Taskwarrior.generalTasks }
                        ];
                    sections.forEach(section => {
                        const tasks = section.tasks.filter(task => !q
                            || normalize(task.description).indexOf(q) !== -1
                            || normalize(task.project).indexOf(q) !== -1
                            || (pickingDepends && task.id !== undefined && String(task.id) === q));
                        if (q && tasks.length === 0)
                            return;
                        result.push({ type: "header", title: section.title, icon: section.icon, count: tasks.length });
                        if (tasks.length === 0)
                            result.push({ type: "empty" });
                        tasks.forEach(task => result.push({ type: "task", task: task }));
                    });
                    return result;
                }

                function toggleFinishedMode() {
                    cancelAddMode();
                    cancelPostponeMode();
                    finishedMode = !finishedMode;
                    searchQuery = "";
                    selectedUuid = "";
                    selectedPosition = 0;
                    Taskwarrior.trackCompleted = finishedMode;
                    if (finishedMode)
                        Taskwarrior.refreshCompleted();
                    reconcileSelection();
                }

                function selectTask(uuid) {
                    selectedUuid = uuid;
                    selectedPosition = Math.max(0, taskRows.findIndex(row => row.task.uuid === uuid));
                    selectedTaskStarted = Boolean(taskRows[selectedPosition]?.task.start);
                    selectedTaskDue = String(taskRows[selectedPosition]?.task.due || "");
                    const index = rows.findIndex(row => row.type === "task" && row.task.uuid === uuid);
                    taskList.currentIndex = index;
                    if (index >= 0)
                        taskList.positionViewAtIndex(index, ListView.Contain);
                }

                function reconcileSelection() {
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
                }

                function enterPostponeMode() {
                    const row = taskRows.find(r => r.task.uuid === selectedUuid);
                    if (!row || Taskwarrior.pendingStates[row.task.uuid])
                        return;
                    cancelAddMode();
                    postponeTaskObj = row.task;
                    postponeInput = "";
                    postponeError = "";
                    postponeMode = true;
                }

                function cancelPostponeMode() {
                    postponeMode = false;
                    postponeInput = "";
                    postponeError = "";
                    postponeTaskObj = null;
                }

                function commitPostpone(rawValue) {
                    let val = String(rawValue || "").trim();
                    if (!val) {
                        cancelPostponeMode();
                        return true;
                    }
                    if (val.charAt(0) === "{") {
                        if (val.charAt(val.length - 1) !== "}") {
                            postponeError = Translation.tr("Close the custom value with }");
                            return false;
                        }
                        val = val.slice(1, -1).trim();
                        if (!val) {
                            cancelPostponeMode();
                            return true;
                        }
                    }
                    Taskwarrior.postponeTask(postponeTaskObj, val);
                    cancelPostponeMode();
                    return true;
                }

                function actOnSelected(complete) {
                    const row = taskRows.find(row => row.task.uuid === selectedUuid);
                    if (!row)
                        return;
                    if (finishedMode) {
                        if (complete)
                            Taskwarrior.restoreTask(selectedUuid);
                        return;
                    }
                    complete ? Taskwarrior.completeTask(selectedUuid) : Taskwarrior.toggleStartTask(row.task);
                }

                Keys.onPressed: event => {
                    const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    const altOrMeta = Boolean(event.modifiers & (Qt.AltModifier | Qt.MetaModifier));
                    if (addMode) {
                        if (ctrl && event.key === Qt.Key_C) {
                            cancelAddMode();
                            event.accepted = true;
                            return;
                        }
                        if (event.key === Qt.Key_Escape) {
                            if (addAdvanced) {
                                if (addStep === "options") {
                                    cancelAddMode();
                                } else {
                                    if (addStep === "project") {
                                        addProjectMatch = addProjectBackup;
                                        addProjectTyped = "";
                                        addProjectIndex = 0;
                                    } else if (addStep === "depends") {
                                        addDepends = addDependsBackup.slice();
                                        addDependsToggled = false;
                                    }
                                    addFieldInput = "";
                                    addErrorMessage = "";
                                    addStep = "options";
                                }
                            } else if (addStep === "priority" && addDueDigits.length > 0) {
                                addDueDigits = "";
                            } else {
                                cancelAddMode();
                            }
                            event.accepted = true;
                            return;
                        }

                        if (!addAdvanced) {
                            // Normal quick-add mode (with optional leading duration e.g. 10d / 10w
                            // and seamless auto-promotion into Advanced mode on any advanced key)
                            if (addStep === "priority") {
                                if (addDueDigits.length > 0) {
                                    if (event.key === Qt.Key_Backspace) {
                                        addDueDigits = ctrl ? "" : addDueDigits.slice(0, -1);
                                    } else if (ctrl && event.key === Qt.Key_U) {
                                        addDueDigits = "";
                                    } else if (!ctrl && !altOrMeta) {
                                        const dig = digitForEvent(event);
                                        const ch = letterForEvent(event, shift);
                                        if (dig && addDueDigits.length < 4) {
                                            addDueDigits += dig;
                                        } else if (ch && /^[hdwmy]$/.test(ch)) {
                                            addDueCustom = addDueDigits + ch;
                                            addDueExplicit = true;
                                            addDueDigits = "";
                                        }
                                    }
                                } else if (!ctrl && !altOrMeta) {
                                    const dig = digitForEvent(event);
                                    const ch = letterForEvent(event, shift);
                                    if (dig && dig !== "0") {
                                        addDueDigits = dig;
                                    } else if (event.key === Qt.Key_N) {
                                        addDueCustom = "";
                                        addDueDayOffset = (addDueDayOffset + (shift ? 4 : 1)) % 5;
                                        addDueExplicit = true;
                                    } else if (event.key === Qt.Key_L) {
                                        addPriority = "L";
                                        addStep = "project";
                                    } else if (event.key === Qt.Key_M) {
                                        addPriority = "M";
                                        addStep = "project";
                                    } else if (event.key === Qt.Key_H) {
                                        addPriority = "H";
                                        addStep = "project";
                                    } else if (ch && advancedFieldDefs[ch]) {
                                        enterAdvancedField(advancedFieldDefs[ch].name);
                                    }
                                }
                            } else if (addStep === "project") {
                                if (event.key === Qt.Key_Backspace) {
                                    if (addProjectTyped.length > 0) {
                                        updateProjectMatch(ctrl ? "" : addProjectTyped.slice(0, -1));
                                    } else if (addProjectMatch) {
                                        addProjectMatch = "";
                                        addProjectIndex = 0;
                                    } else {
                                        addPriority = "";
                                        addStep = "priority";
                                    }
                                } else if (ctrl && event.key === Qt.Key_U) {
                                    updateProjectMatch("");
                                } else if (event.key === Qt.Key_Space) {
                                    addStep = "description";
                                } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !shift) || (ctrl && event.key === Qt.Key_N)) {
                                    cycleProjectMatch(1);
                                } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (shift && event.key === Qt.Key_Tab) || (ctrl && event.key === Qt.Key_P)) {
                                    cycleProjectMatch(-1);
                                } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f\s]/.test(event.text)) {
                                    const candidate = addProjectTyped + event.text;
                                    const matches = matchingProjects(candidate);
                                    if (matches.length > 0) {
                                        addProjectTyped = candidate;
                                        addProjectIndex = 0;
                                        addProjectMatch = matches[0];
                                    }
                                }
                            } else if (addStep === "description") {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    submitAddTask(shift);
                                } else if (ctrl && event.key === Qt.Key_U) {
                                    addDescription = "";
                                } else if (event.key === Qt.Key_Backspace) {
                                    if (addDescription.length > 0)
                                        addDescription = ctrl ? "" : addDescription.slice(0, -1);
                                    else
                                        addStep = "project";
                                } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f]/.test(event.text)) {
                                    addDescription += event.text;
                                }
                            }
                        } else {
                            // Advanced t-style composer mode
                            if (addStep === "options") {
                                if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    addErrorMessage = "";
                                    addStep = "description";
                                } else if (!ctrl && !altOrMeta) {
                                    const ch = letterForEvent(event, shift);
                                    if (event.key === Qt.Key_N) {
                                        addDueCustom = "";
                                        if (!addDueExplicit) {
                                            addDueDayOffset = shift ? 4 : 0;
                                            addDueExplicit = true;
                                        } else {
                                            addDueDayOffset = (addDueDayOffset + (shift ? 4 : 1)) % 5;
                                        }
                                        addErrorMessage = "";
                                    } else if (ch && advancedFieldDefs[ch]) {
                                        enterAdvancedField(advancedFieldDefs[ch].name);
                                    }
                                }
                            } else if (addStep === "priority") {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Backspace) {
                                    setAddField("priority", "");
                                    addStep = "options";
                                } else if (!ctrl && !altOrMeta) {
                                    const ch = letterForEvent(event, false);
                                    if (ch === "h" || ch === "m" || ch === "l") {
                                        setAddField("priority", ch.toUpperCase());
                                        addStep = "options";
                                    } else if (ch === "n") {
                                        setAddField("priority", "");
                                        addStep = "options";
                                    }
                                }
                            } else if (addStep === "project") {
                                if (addFieldInput.length > 0) {
                                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        commitAdvancedFieldInput("project", addFieldInput);
                                    } else if (ctrl && event.key === Qt.Key_U) {
                                        addFieldInput = "";
                                        addErrorMessage = "";
                                    } else if (event.key === Qt.Key_Backspace) {
                                        addFieldInput = ctrl ? "" : addFieldInput.slice(0, -1);
                                        addErrorMessage = "";
                                    } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f\s]/.test(event.text)) {
                                        addFieldInput += event.text;
                                        addErrorMessage = "";
                                    }
                                } else {
                                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                        if (addProjectTyped.length === 0 && !addProjectMatch)
                                            setAddField("project", "");
                                        else
                                            setAddField("project", addProjectMatch);
                                        addStep = "options";
                                    } else if (event.key === Qt.Key_Backspace) {
                                        if (addProjectTyped.length > 0) {
                                            updateProjectMatch(ctrl ? "" : addProjectTyped.slice(0, -1));
                                        } else if (addProjectMatch) {
                                            addProjectMatch = "";
                                            addProjectIndex = 0;
                                        }
                                    } else if (ctrl && event.key === Qt.Key_U) {
                                        updateProjectMatch("");
                                    } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !shift) || (ctrl && event.key === Qt.Key_N)) {
                                        cycleProjectMatch(1);
                                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (shift && event.key === Qt.Key_Tab) || (ctrl && event.key === Qt.Key_P)) {
                                        cycleProjectMatch(-1);
                                    } else if (!ctrl && !altOrMeta && event.text === "{" && addProjectTyped.length === 0) {
                                        addFieldInput = "{";
                                        addProjectMatch = "";
                                    } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f\s]/.test(event.text)) {
                                        const candidate = addProjectTyped + event.text;
                                        const matches = matchingProjects(candidate);
                                        if (matches.length > 0) {
                                            addProjectTyped = candidate;
                                            addProjectIndex = 0;
                                            addProjectMatch = matches[0];
                                        }
                                    }
                                }
                            } else if (addStep === "depends") {
                                if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !shift)
                                    || (ctrl && event.key === Qt.Key_N) || (shift && event.key === Qt.Key_J)) {
                                    moveSelection(1);
                                } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab
                                    || (shift && event.key === Qt.Key_Tab) || (ctrl && event.key === Qt.Key_P)
                                    || (shift && event.key === Qt.Key_K)) {
                                    moveSelection(-1);
                                } else if (event.key === Qt.Key_Space) {
                                    const row = taskRows.find(r => r.task.uuid === selectedUuid) || (taskRows.length > 0 ? taskRows[0] : null);
                                    if (row) {
                                        toggleDependsTask(row.task);
                                        addFieldInput = "";
                                        addErrorMessage = "";
                                        reconcileSelection();
                                    }
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    const trimmed = addFieldInput.trim();
                                    const row = taskRows.find(r => r.task.uuid === selectedUuid) || (taskRows.length > 0 ? taskRows[0] : null);
                                    if (addDependsToggled) {
                                        if (trimmed.length > 0 && row)
                                            addDependsTaskIfMissing(row.task);
                                        addFieldInput = "";
                                        addErrorMessage = "";
                                        addStep = "options";
                                    } else if (trimmed.length > 0) {
                                        if (row) {
                                            addDependsTaskIfMissing(row.task);
                                            addFieldInput = "";
                                            addErrorMessage = "";
                                            addStep = "options";
                                        } else {
                                            commitAdvancedFieldInput("depends", trimmed);
                                        }
                                    } else {
                                        addDepends = [];
                                        setAddField("depends", "");
                                        addFieldInput = "";
                                        addErrorMessage = "";
                                        addStep = "options";
                                    }
                                } else if (ctrl && event.key === Qt.Key_U) {
                                    addFieldInput = "";
                                    addErrorMessage = "";
                                    reconcileSelection();
                                } else if (event.key === Qt.Key_Backspace) {
                                    addFieldInput = ctrl ? "" : addFieldInput.slice(0, -1);
                                    addErrorMessage = "";
                                    reconcileSelection();
                                } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f\s]/.test(event.text)) {
                                    addFieldInput += event.text;
                                    addErrorMessage = "";
                                    reconcileSelection();
                                }
                            } else if (addStep === "description") {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    submitAddTask(shift);
                                } else if (ctrl && event.key === Qt.Key_U) {
                                    addDescription = "";
                                    addErrorMessage = "";
                                } else if (event.key === Qt.Key_Backspace) {
                                    if (addDescription.length > 0) {
                                        addDescription = ctrl ? "" : addDescription.slice(0, -1);
                                        addErrorMessage = "";
                                    } else {
                                        addErrorMessage = "";
                                        addStep = "options";
                                    }
                                } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f]/.test(event.text)) {
                                    addDescription += event.text;
                                    addErrorMessage = "";
                                }
                            } else {
                                // Generic Advanced field input (date fields, depends, recur, tags)
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    commitAdvancedFieldInput(addStep, addFieldInput);
                                } else if (ctrl && event.key === Qt.Key_U) {
                                    addFieldInput = "";
                                    addErrorMessage = "";
                                } else if (event.key === Qt.Key_Backspace) {
                                    addFieldInput = ctrl ? "" : addFieldInput.slice(0, -1);
                                    addErrorMessage = "";
                                } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f]/.test(event.text)) {
                                    const allowSpace = (addStep === "tags") || (addFieldInput.length > 0 && addFieldInput.charAt(0) === "{");
                                    if (!allowSpace && /\s/.test(event.text)) {
                                        event.accepted = true;
                                        return;
                                    }
                                    addFieldInput += event.text;
                                    addErrorMessage = "";
                                    if (advancedDateFields[addStep] && /^(?:[1-9][0-9]*)?[hdwmy]$/.test(addFieldInput)) {
                                        commitAdvancedFieldInput(addStep, addFieldInput);
                                    }
                                }
                            }
                        }
                        event.accepted = true;
                        return;
                    }
                    if (postponeMode) {
                        if (event.key === Qt.Key_Escape || (ctrl && event.key === Qt.Key_C)) {
                            cancelPostponeMode();
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            commitPostpone(postponeInput);
                        } else if (ctrl && event.key === Qt.Key_U) {
                            postponeInput = "";
                            postponeError = "";
                        } else if (event.key === Qt.Key_Backspace) {
                            postponeInput = ctrl ? "" : postponeInput.slice(0, -1);
                            postponeError = "";
                        } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f]/.test(event.text)) {
                            const allowSpace = postponeInput.length > 0 && postponeInput.charAt(0) === "{";
                            if (!allowSpace && /\s/.test(event.text)) {
                                event.accepted = true;
                                return;
                            }
                            postponeInput += event.text;
                            postponeError = "";
                            if (/^(?:[1-9][0-9]*)?[hdwmy]$/.test(postponeInput))
                                commitPostpone(postponeInput);
                        }
                        event.accepted = true;
                        return;
                    }
                    if (event.key === Qt.Key_Escape) {
                        if (searchQuery)
                            searchQuery = "";
                        else if (finishedMode)
                            toggleFinishedMode();
                        else
                            GlobalStates.clockPopupOpen = false;
                    } else if (ctrl && event.key === Qt.Key_U) {
                        searchQuery = "";
                    } else if (event.key === Qt.Key_Backspace) {
                        searchQuery = ctrl ? "" : searchQuery.slice(0, -1);
                    } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !shift)
                        || (ctrl && event.key === Qt.Key_N) || (shift && event.key === Qt.Key_J)) {
                        moveSelection(1);
                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (shift && event.key === Qt.Key_Tab)
                        || (ctrl && event.key === Qt.Key_P) || (shift && event.key === Qt.Key_K)) {
                        moveSelection(-1);
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        actOnSelected(true);
                    } else if (shift && event.key === Qt.Key_S) {
                        if (!finishedMode)
                            actOnSelected(false);
                    } else if (!ctrl && shift && event.key === Qt.Key_P) {
                        if (!finishedMode)
                            enterPostponeMode();
                    } else if (shift && event.key === Qt.Key_T) {
                        if (!finishedMode)
                            enterAddMode();
                    } else if (!ctrl && shift && event.key === Qt.Key_F) {
                        toggleFinishedMode();
                    } else if (!ctrl && shift && event.key === Qt.Key_U) {
                        Taskwarrior.undoLastAction();
                    } else if (!ctrl && !altOrMeta && event.text && !/[\x00-\x1f\x7f]/.test(event.text)) {
                        searchQuery += normalize(event.text);
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                ColumnLayout {
                    anchors { fill: parent; margins: 8 }
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: -7
                        Layout.rightMargin: -7
                        Layout.topMargin: -7
                        implicitHeight: headerRow.implicitHeight + 14
                        topLeftRadius: Math.max(0, controller.radius - 1)
                        topRightRadius: Math.max(0, controller.radius - 1)
                        bottomLeftRadius: 0
                        bottomRightRadius: 0
                        color: Appearance.colors.colMenuChromeOverlay

                        RowLayout {
                            id: headerRow
                            anchors { fill: parent; margins: 8 }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                StyledText {
                                    Layout.fillWidth: true
                                    text: Qt.formatDate(DateTime.clock.date, "dddd, MMMM d")
                                    font.pixelSize: Appearance.font.pixelSize.large
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnLayer0
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    text: controller.finishedMode
                                        ? Translation.tr("Finished") + " " + Taskwarrior.completedTasks.length + " · " + Translation.tr("Last 15")
                                        : Translation.tr("Active") + " " + Taskwarrior.activeTasks.length
                                            + " · " + Translation.tr("Today") + " " + Taskwarrior.todayTasks.length
                                            + " · " + Translation.tr("General") + " " + Taskwarrior.generalTasks.length
                                    color: Appearance.colors.colSubtext
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                }
                            }
                            StyledText {
                                text: DateTime.time
                                color: Appearance.colors.colPrimary
                                font.pixelSize: Appearance.font.pixelSize.large
                            }
                            MaterialSymbol {
                                visible: Taskwarrior.syncing
                                text: "sync"
                                iconSize: 18
                                color: Appearance.colors.colSubtext
                                NumberAnimation on rotation { from: 0; to: 360; duration: 1400; loops: Animation.Infinite; running: Taskwarrior.syncing }
                            }
                            Rectangle {
                                implicitWidth: 30
                                implicitHeight: 30
                                radius: Appearance.rounding.small
                                opacity: !Taskwarrior.loading ? 1 : 0.4
                                color: refreshMouse.pressed ? Appearance.colors.colLayer1Active
                                    : refreshMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "refresh"
                                    iconSize: 20
                                    color: Appearance.colors.colPrimary
                                }
                                MouseArea {
                                    id: refreshMouse
                                    anchors.fill: parent
                                    enabled: !Taskwarrior.loading
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Taskwarrior.refresh();
                                        if (controller.finishedMode)
                                            Taskwarrior.refreshCompleted();
                                        controller.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        id: addTaskBar
                        Layout.fillWidth: true
                        visible: controller.addMode
                        implicitHeight: (controller.addAdvanced ? advancedAddColumn.implicitHeight : addTaskRow.implicitHeight) + 12
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer1
                        border.width: 1
                        border.color: Appearance.colors.colPrimary

                        RowLayout {
                            id: addTaskRow
                            visible: !controller.addAdvanced
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                            spacing: 6

                            MaterialSymbol {
                                text: "add_task"
                                iconSize: 18
                                color: Appearance.colors.colPrimary
                            }

                            Rectangle {
                                id: dueBadgeRect
                                readonly property bool dueHighlighted: controller.addDueDigits.length > 0 || Boolean(controller.addDueCustom) || controller.addDueDayOffset > 0
                                radius: Appearance.rounding.verysmall
                                color: Appearance.colors.colLayer2
                                border.width: controller.addStep === "priority" && dueBadgeRect.dueHighlighted ? 1 : 0
                                border.color: Appearance.colors.colPrimary
                                implicitWidth: todayBadge.implicitWidth + 10
                                implicitHeight: todayBadge.implicitHeight + 4
                                StyledText {
                                    id: todayBadge
                                    anchors.centerIn: parent
                                    text: controller.addDueLabel()
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: dueBadgeRect.dueHighlighted ? Font.Bold : Font.Normal
                                    color: dueBadgeRect.dueHighlighted ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }
                            }

                            Rectangle {
                                radius: Appearance.rounding.verysmall
                                color: controller.addStep === "priority" ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer2
                                implicitWidth: prioBadge.implicitWidth + 10
                                implicitHeight: prioBadge.implicitHeight + 4
                                StyledText {
                                    id: prioBadge
                                    anchors.centerIn: parent
                                    text: controller.addStep === "priority"
                                        ? Translation.tr("Prio: L / M / H")
                                        : controller.addPriority
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.Bold
                                    color: controller.addStep === "priority"
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colPrimary
                                }
                            }

                            Rectangle {
                                visible: controller.addStep === "project" || (controller.addStep === "description" && Boolean(controller.addProjectMatch))
                                radius: Appearance.rounding.verysmall
                                color: Appearance.colors.colLayer2
                                border.width: controller.addStep === "project" ? 1 : 0
                                border.color: Appearance.colors.colPrimary
                                implicitWidth: projectRow.implicitWidth + 10
                                implicitHeight: projectRow.implicitHeight + 4

                                Row {
                                    id: projectRow
                                    anchors.centerIn: parent
                                    spacing: 0

                                    StyledText {
                                        visible: controller.addStep === "project" && !controller.addProjectMatch
                                        text: Translation.tr("Project…")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                    StyledText {
                                        visible: Boolean(controller.addProjectMatch)
                                        text: controller.addStep === "project" && controller.addProjectTyped.length > 0
                                            ? controller.addProjectMatch.slice(0, controller.addProjectTyped.length)
                                            : controller.addProjectMatch
                                        textFormat: Text.PlainText
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Bold
                                        color: controller.addStep === "project" ? Appearance.colors.colOnLayer0 : Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        visible: controller.addStep === "project" && Boolean(controller.addProjectMatch)
                                            && controller.addProjectTyped.length > 0
                                            && controller.addProjectMatch.length > controller.addProjectTyped.length
                                        text: controller.addProjectMatch.slice(controller.addProjectTyped.length)
                                        textFormat: Text.PlainText
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }

                            StyledText {
                                visible: controller.addStep === "project" && controller.addProjectMatches.length > 1
                                text: "(" + controller.addProjectMatches.length + ")"
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }

                            StyledText {
                                visible: controller.addStep === "description"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: controller.addDescription ? (controller.addDescription + "▏") : Translation.tr("Task name…")
                                textFormat: Text.PlainText
                                elide: Text.ElideLeft
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: controller.addDescription ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                            }

                            Item {
                                visible: controller.addStep !== "description"
                                Layout.fillWidth: true
                            }
                        }

                        ColumnLayout {
                            id: advancedAddColumn
                            visible: controller.addAdvanced
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                            spacing: 6

                            RowLayout {
                                visible: controller.addStep === "description"
                                Layout.fillWidth: true
                                spacing: 6

                                MaterialSymbol {
                                    text: "add_task"
                                    iconSize: 18
                                    color: Appearance.colors.colPrimary
                                }

                                Rectangle {
                                    radius: Appearance.rounding.verysmall
                                    color: Appearance.colors.colPrimaryContainer
                                    implicitWidth: advDescBadge.implicitWidth + 10
                                    implicitHeight: advDescBadge.implicitHeight + 4
                                    StyledText {
                                        id: advDescBadge
                                        anchors.centerIn: parent
                                        text: Translation.tr("Task")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: controller.addDescription ? (controller.addDescription + "▏") : Translation.tr("Task name…")
                                    textFormat: Text.PlainText
                                    elide: Text.ElideLeft
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: controller.addDescription ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                                }
                            }

                            Rectangle {
                                visible: controller.addStep === "description"
                                Layout.fillWidth: true
                                implicitHeight: 1
                                color: Appearance.colors.colOutlineVariant
                                opacity: 0.6
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 4
                                columnSpacing: 6
                                rowSpacing: 4

                                Repeater {
                                    model: controller.advancedLegendKeys
                                    delegate: Rectangle {
                                        id: legendCell
                                        required property string modelData
                                        readonly property var def: controller.advancedFieldDefs[modelData]
                                        readonly property string fieldName: def ? def.name : ""
                                        readonly property bool isEditing: controller.addStep === fieldName
                                        readonly property string valueText: fieldName ? controller.fieldDisplayValue(fieldName) : ""
                                        readonly property bool isSet: valueText.length > 0

                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        implicitHeight: cellRow.implicitHeight + 6
                                        radius: Appearance.rounding.verysmall
                                        color: legendCell.isEditing
                                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.86)
                                            : "transparent"
                                        border.width: legendCell.isEditing ? 1 : 0
                                        border.color: Appearance.colors.colPrimary

                                        RowLayout {
                                            id: cellRow
                                            anchors {
                                                left: parent.left
                                                right: parent.right
                                                verticalCenter: parent.verticalCenter
                                                leftMargin: 5
                                                rightMargin: 5
                                            }
                                            spacing: 5

                                            StyledText {
                                                text: controller.formattedLegendWord(legendCell.modelData, legendCell.fieldName)
                                                textFormat: Text.StyledText
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                color: (legendCell.isEditing || legendCell.isSet)
                                                    ? Appearance.colors.colOnLayer0
                                                    : Appearance.colors.colSubtext
                                            }

                                            // Priority prompt inline next to "priority"
                                            StyledText {
                                                visible: legendCell.isEditing && legendCell.fieldName === "priority"
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: "h/m/l/n"
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.Medium
                                                color: Appearance.colors.colPrimary
                                                elide: Text.ElideRight
                                            }

                                            // Project live autocomplete inline next to "Project"
                                            Row {
                                                visible: legendCell.isEditing && legendCell.fieldName === "project" && controller.addFieldInput.length === 0
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                clip: true
                                                spacing: 0

                                                StyledText {
                                                    visible: !controller.addProjectMatch
                                                    text: "▏"
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    color: Appearance.colors.colPrimary
                                                }
                                                StyledText {
                                                    visible: Boolean(controller.addProjectMatch)
                                                    text: controller.addProjectTyped.length > 0
                                                        ? controller.addProjectMatch.slice(0, controller.addProjectTyped.length)
                                                        : controller.addProjectMatch
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    font.weight: Font.Bold
                                                    color: Appearance.colors.colOnLayer0
                                                }
                                                StyledText {
                                                    visible: Boolean(controller.addProjectMatch)
                                                        && controller.addProjectTyped.length > 0
                                                        && controller.addProjectMatch.length > controller.addProjectTyped.length
                                                    text: controller.addProjectMatch.slice(controller.addProjectTyped.length)
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    color: Appearance.colors.colSubtext
                                                }
                                                StyledText {
                                                    visible: controller.addProjectMatches.length > 1
                                                    text: " (" + controller.addProjectMatches.length + ")"
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    color: Appearance.colors.colSubtext
                                                }
                                            }

                                            // Generic text/date field live input (and {custom} project, depends search)
                                            StyledText {
                                                visible: legendCell.isEditing
                                                    && legendCell.fieldName !== "priority"
                                                    && (legendCell.fieldName !== "project" || controller.addFieldInput.length > 0)
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: {
                                                    const base = controller.addFieldInput ? (controller.addFieldInput + "▏") : "▏";
                                                    if (legendCell.fieldName === "depends" && controller.addDepends.length > 0)
                                                        return base + " (" + controller.addDepends.length + ")";
                                                    return base;
                                                }
                                                textFormat: Text.PlainText
                                                elide: Text.ElideLeft
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.Medium
                                                color: Appearance.colors.colOnLayer0
                                            }

                                            // Committed value inline next to the item
                                            StyledText {
                                                visible: !legendCell.isEditing && legendCell.isSet
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: legendCell.valueText
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.Medium
                                                color: Appearance.colors.colPrimary
                                            }

                                            Item {
                                                visible: !legendCell.isEditing && !legendCell.isSet
                                                Layout.fillWidth: true
                                            }
                                        }
                                    }
                                }
                            }

                            StyledText {
                                visible: Boolean(controller.addErrorMessage)
                                Layout.fillWidth: true
                                text: controller.addErrorMessage
                                textFormat: Text.PlainText
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colError
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    Rectangle {
                        id: postponeBar
                        Layout.fillWidth: true
                        visible: controller.postponeMode
                        implicitHeight: postponeColumn.implicitHeight + 12
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer1
                        border.width: 1
                        border.color: Appearance.colors.colPrimary

                        ColumnLayout {
                            id: postponeColumn
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                MaterialSymbol {
                                    text: "schedule_send"
                                    iconSize: 18
                                    color: Appearance.colors.colPrimary
                                }

                                Rectangle {
                                    radius: Appearance.rounding.verysmall
                                    color: Appearance.colors.colPrimaryContainer
                                    implicitWidth: postponeBadge.implicitWidth + 10
                                    implicitHeight: postponeBadge.implicitHeight + 4
                                    StyledText {
                                        id: postponeBadge
                                        anchors.centerIn: parent
                                        text: Translation.tr("Push back")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }
                                }

                                StyledText {
                                    Layout.maximumWidth: 220
                                    text: controller.postponeTaskObj ? (controller.postponeTaskObj.description || "") : ""
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: controller.postponeInput ? (controller.postponeInput + "▏") : Translation.tr("1d / 2w / 4h / {date}…")
                                    textFormat: Text.PlainText
                                    elide: Text.ElideLeft
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: controller.postponeInput ? Font.Medium : Font.Normal
                                    color: controller.postponeInput ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                                }
                            }

                            StyledText {
                                visible: Boolean(controller.postponeError)
                                Layout.fillWidth: true
                                text: controller.postponeError
                                textFormat: Text.PlainText
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colError
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: !controller.addMode && !controller.postponeMode && Boolean(controller.searchQuery)
                        text: Translation.tr("Filter:") + " " + controller.searchQuery
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        visible: Boolean(Taskwarrior.error)
                        text: Taskwarrior.error
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        color: Appearance.colors.colError
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Appearance.colors.colOutlineVariant }

                    RowLayout {
                        Layout.fillWidth: true
                        // Match the task rows' padding and scrollbar allowance.
                        Layout.leftMargin: 8
                        Layout.rightMargin: 16
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: Translation.tr("Task")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                        ClockTaskColumn { columnWidth: root.taskColumns.project; text: Translation.tr("Project") }
                        ClockTaskColumn { columnWidth: root.taskColumns.due; text: controller.finishedMode ? Translation.tr("Finished") : Translation.tr("Due"); horizontalAlignment: Text.AlignRight }
                        ClockTaskColumn { visible: controller.showTags; columnWidth: root.taskColumns.tags; text: Translation.tr("Tags") }
                        ClockTaskColumn { columnWidth: root.taskColumns.urgency; text: Translation.tr("Urgency"); horizontalAlignment: Text.AlignRight }
                        Item { Layout.minimumWidth: root.taskColumns.actions; Layout.maximumWidth: root.taskColumns.actions }
                    }

                    StyledListView {
                        id: taskList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        focus: false
                        keyNavigationEnabled: false
                        animateAppearance: false
                        animateRemove: false
                        spacing: 2
                        model: controller.rows
                        delegate: Loader {
                            id: rowLoader
                            required property var modelData
                            width: taskList.width - 8
                            sourceComponent: modelData.type === "task" ? taskComponent
                                : modelData.type === "header" ? headerComponent : emptyComponent

                            Component {
                                id: taskComponent
                                ClockTaskItem {
                                    task: rowLoader.modelData.task
                                    columns: root.taskColumns
                                    dueText: controller.finishedMode ? root.finishedLabel(task) : root.dueLabel(task)
                                    showTags: controller.showTags
                                    selected: controller.selectedUuid === task.uuid
                                    dependsPickerMode: controller.pickingDepends
                                    dependsChecked: controller.pickingDepends && controller.isDependsSelected(task.uuid)
                                    finishedMode: controller.finishedMode
                                    searchQuery: controller.activeListQuery
                                    pendingState: Taskwarrior.pendingStates[task.uuid] || ""
                                    onSelectedByPointer: {
                                        controller.selectTask(task.uuid);
                                        if (controller.pickingDepends) {
                                            controller.toggleDependsTask(task);
                                            controller.addFieldInput = "";
                                        }
                                        controller.forceActiveFocus();
                                    }
                                    onCompleteRequested: Taskwarrior.completeTask(task.uuid)
                                    onRestoreRequested: Taskwarrior.restoreTask(task.uuid)
                                    onToggleStartRequested: Taskwarrior.toggleStartTask(task)
                                }
                            }
                            Component {
                                id: headerComponent
                                RowLayout {
                                    implicitHeight: 24
                                    spacing: 6
                                    MaterialSymbol { text: rowLoader.modelData.icon; iconSize: 20; color: Appearance.colors.colPrimary }
                                    StyledText {
                                        text: rowLoader.modelData.title + " · " + rowLoader.modelData.count
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colPrimary
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                            }
                            Component {
                                id: emptyComponent
                                StyledText {
                                    padding: 4
                                    text: Translation.tr("No tasks")
                                    color: Appearance.colors.colSubtext
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                }
                            }
                        }
                        StyledText {
                            anchors.centerIn: parent
                            visible: controller.rows.length === 0
                            text: Translation.tr("No matching tasks")
                            color: Appearance.colors.colSubtext
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: -7
                        Layout.rightMargin: -7
                        Layout.bottomMargin: -7
                        implicitHeight: footerHint.implicitHeight + 14
                        topLeftRadius: 0
                        topRightRadius: 0
                        bottomLeftRadius: Math.max(0, controller.radius - 1)
                        bottomRightRadius: Math.max(0, controller.radius - 1)
                        color: Appearance.colors.colMenuChromeOverlay

                        Rectangle {
                            anchors { top: parent.top; left: parent.left; right: parent.right }
                            height: 1
                            color: Appearance.colors.colOutlineVariant
                        }

                        StyledText {
                            id: footerHint
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                            text: {
                                if (controller.postponeMode) {
                                    return Translation.tr("Duration (d, 3d, 2w, 4h) or {date} + Enter")
                                        + " · Esc / Ctrl+C " + Translation.tr("Cancel");
                                }
                                if (controller.addMode) {
                                    if (controller.addAdvanced) {
                                        if (controller.addStep === "options")
                                            return "Space " + Translation.tr("Task name")
                                                + " · N " + Translation.tr("Day")
                                                + " · Esc / Ctrl+C " + Translation.tr("Cancel");
                                        if (controller.addStep === "description")
                                            return Translation.tr("Type task name") + " · Enter " + Translation.tr("Add")
                                                + " · Shift+Enter " + Translation.tr("Add another")
                                                + " · Esc " + Translation.tr("Back") + " · Ctrl+C " + Translation.tr("Cancel");
                                        const def = controller.fieldDefByName(controller.addStep);
                                        return (def ? def.hint + " · " : "") + "Esc " + Translation.tr("Back") + " · Ctrl+C " + Translation.tr("Cancel");
                                    }
                                    if (controller.addStep === "priority") {
                                        if (controller.addDueDigits.length > 0)
                                            return "h/d/w/m/y " + Translation.tr("Unit") + " · Backspace " + Translation.tr("Edit") + " · Esc " + Translation.tr("Clear");
                                        return "L/M/H " + Translation.tr("Priority")
                                            + " · N " + Translation.tr("Next day")
                                            + " · 10d/10w " + Translation.tr("Due")
                                            + " · d/p/P/t… " + Translation.tr("Advanced")
                                            + " · Esc " + Translation.tr("Cancel");
                                    }
                                    if (controller.addStep === "project")
                                        return Translation.tr("Type project") + " · Tab " + Translation.tr("Next")
                                            + " · Space " + Translation.tr("Task name") + " · Esc " + Translation.tr("Cancel");
                                    return Translation.tr("Type task name") + " · Enter " + Translation.tr("Add")
                                        + " · Shift+Enter " + Translation.tr("Add another")
                                        + " · Backspace " + Translation.tr("Back") + " · Esc " + Translation.tr("Cancel");
                                }
                                if (controller.finishedMode) {
                                    return "Enter " + Translation.tr("Restore")
                                        + " · Shift+F " + Translation.tr("Back")
                                        + (Taskwarrior.canUndo ? " · Shift+U " + Translation.tr("Undo") : "")
                                        + " · " + Translation.tr("Type to filter");
                                }
                                return "Enter " + Translation.tr("Done") + " · Shift+S " + Translation.tr("Start/Stop")
                                    + " · Shift+P " + Translation.tr("Push back")
                                    + " · Shift+T " + Translation.tr("New")
                                    + " · Shift+F " + Translation.tr("Finished")
                                    + (Taskwarrior.canUndo ? " · Shift+U " + Translation.tr("Undo") : "")
                                    + " · " + Translation.tr("Type to filter");
                            }
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
    }

    function open() {
        GlobalStates.clockPopupScreen = null;
        GlobalStates.clockPopupOpen = true;
    }

    IpcHandler {
        target: "clockPopup"
        function toggle(): void { GlobalStates.clockPopupOpen ? GlobalStates.clockPopupOpen = false : root.open(); }
        function open(): void { root.open(); }
        function close(): void { GlobalStates.clockPopupOpen = false; }
    }

    GlobalShortcut {
        name: "clockPopupToggle"
        description: "Toggles the clock task popup"
        onPressed: GlobalStates.clockPopupOpen ? GlobalStates.clockPopupOpen = false : root.open()
    }
}
