pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

Scope {
    id: root

    // The bar supplies its screen on click; keyboard/IPC opens use the focused one.
    property var popupScreen: null
    // Measure the complete displayed categories, independent of search, so
    // typing a filter never resizes the window or shifts its columns.
    readonly property var layoutTasks: Taskwarrior.activeTasks.concat(Taskwarrior.todayTasks, Taskwarrior.generalTasks)
    readonly property bool showTaskTags: layoutTasks.some(task => (task.tags || []).length > 0)
    readonly property int availablePopupWidth: Math.max(1, (popupScreen?.width || 1920) - Appearance.sizes.verticalBarWidth - 24)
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

    function dueLabel(task) {
        const due = Taskwarrior.parseTaskDate(task.due);
        if (isNaN(due.getTime()))
            return "";
        const now = Taskwarrior.now;
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const dueDay = new Date(due.getFullYear(), due.getMonth(), due.getDate());
        // Round local midnights to account for daylight-saving transitions.
        const days = Math.round((dueDay.getTime() - today.getTime()) / 86400000);
        if (days === 0)
            return Translation.tr("Today") + " " + Qt.formatTime(due, "HH:mm");
        const distance = Math.abs(days);
        const duration = distance >= 30 ? Math.floor(distance / 30) + "m"
            : distance >= 7 ? Math.floor(distance / 7) + "w" : distance + "d";
        return duration + (days < 0 ? " " + Translation.tr("ago") : "");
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
                root.popupScreen = GlobalStates.clockPopupScreen
                    || Quickshell.screens.find(screen => screen.name === Hyprland.focusedMonitor?.name) || null;
                Taskwarrior.refresh();
            }
        }
    }

    LazyLoader {
        active: GlobalStates.clockPopupOpen
        component: PanelWindow {
            id: panelWindow
            screen: root.popupScreen
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"
            implicitWidth: root.popupWidth
            implicitHeight: Math.min(680, (screen?.height || 1200) - 24)
            WlrLayershell.namespace: "quickshell:popup"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            anchors {
                top: true
                left: !Config.options.bar.bottom
                right: Config.options.bar.bottom
            }
            margins {
                top: 4
                left: Appearance.sizes.verticalBarWidth + 4
                right: Appearance.sizes.verticalBarWidth + 4
            }

            Component.onCompleted: {
                GlobalFocusGrab.addDismissable(panelWindow);
                Qt.callLater(() => controller.forceActiveFocus());
            }
            Component.onDestruction: GlobalFocusGrab.removeDismissable(panelWindow)
            Connections {
                target: GlobalFocusGrab
                function onDismissed() { GlobalStates.clockPopupOpen = false; }
            }

            Rectangle {
                id: controller
                objectName: "clockTaskController"
                anchors.fill: parent
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer0Base
                border.width: 1
                border.color: Appearance.colors.colPrimaryContainer
                focus: true

                property string searchQuery: ""
                property string selectedUuid: ""
                property int selectedPosition: 0
                readonly property var rows: buildRows()
                readonly property var taskRows: rows.filter(row => row.type === "task")
                readonly property bool showTags: root.showTaskTags
                onTaskRowsChanged: Qt.callLater(reconcileSelection)

                function normalize(value) { return String(value || "").replace(/\s+/g, "").toLowerCase(); }

                function buildRows() {
                    const result = [];
                    const sections = [
                        { title: Translation.tr("Active"), icon: "play_circle", tasks: Taskwarrior.activeTasks },
                        { title: Translation.tr("Today"), icon: "today", tasks: Taskwarrior.todayTasks },
                        { title: Translation.tr("General"), icon: "checklist", tasks: Taskwarrior.generalTasks }
                    ];
                    sections.forEach(section => {
                        const tasks = section.tasks.filter(task => !searchQuery
                            || normalize(task.description).indexOf(searchQuery) !== -1
                            || normalize(task.project).indexOf(searchQuery) !== -1);
                        if (searchQuery && tasks.length === 0)
                            return;
                        result.push({ type: "header", title: section.title, icon: section.icon, count: tasks.length });
                        if (tasks.length === 0)
                            result.push({ type: "empty" });
                        tasks.forEach(task => result.push({ type: "task", task: task }));
                    });
                    return result;
                }

                function selectTask(uuid) {
                    selectedUuid = uuid;
                    selectedPosition = Math.max(0, taskRows.findIndex(row => row.task.uuid === uuid));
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
                    selectTask(matching ? selectedUuid : taskRows[Math.min(selectedPosition, taskRows.length - 1)].task.uuid);
                }

                function moveSelection(delta) {
                    if (taskRows.length === 0)
                        return;
                    const index = taskRows.findIndex(row => row.task.uuid === selectedUuid);
                    const next = index < 0 ? (delta > 0 ? 0 : taskRows.length - 1)
                        : (index + delta + taskRows.length) % taskRows.length;
                    selectTask(taskRows[next].task.uuid);
                }

                function actOnSelected(complete) {
                    const row = taskRows.find(row => row.task.uuid === selectedUuid);
                    if (!row)
                        return;
                    complete ? Taskwarrior.completeTask(selectedUuid) : Taskwarrior.toggleStartTask(row.task);
                }

                Keys.onPressed: event => {
                    const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    if (event.key === Qt.Key_Escape) {
                        if (searchQuery)
                            searchQuery = "";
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
                        actOnSelected(false);
                    } else if (!ctrl && !(event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) && event.text && !/[\x00-\x1f\x7f]/.test(event.text)) {
                        searchQuery += normalize(event.text);
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                ColumnLayout {
                    anchors { fill: parent; margins: 8 }
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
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
                                text: Translation.tr("Active") + " " + Taskwarrior.activeTasks.length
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
                        RippleButton {
                            implicitWidth: 30
                            implicitHeight: 30
                            focusPolicy: Qt.NoFocus
                            enabled: !Taskwarrior.loading
                            onClicked: { Taskwarrior.refresh(); controller.forceActiveFocus(); }
                            contentItem: MaterialSymbol { text: "refresh"; iconSize: 20; color: Appearance.colors.colPrimary }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: Boolean(controller.searchQuery)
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
                        ClockTaskColumn { columnWidth: root.taskColumns.due; text: Translation.tr("Due"); horizontalAlignment: Text.AlignRight }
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
                                    dueText: root.dueLabel(task)
                                    showTags: controller.showTags
                                    selected: controller.selectedUuid === task.uuid
                                    searchQuery: controller.searchQuery
                                    pendingState: Taskwarrior.pendingStates[task.uuid] || ""
                                    onSelectedByPointer: { controller.selectTask(task.uuid); controller.forceActiveFocus(); }
                                    onCompleteRequested: Taskwarrior.completeTask(task.uuid)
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

                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Appearance.colors.colOutlineVariant }
                    StyledText {
                        Layout.fillWidth: true
                        text: "Enter " + Translation.tr("Done") + " · Shift+S " + Translation.tr("Start/Stop")
                            + " · " + Translation.tr("Type to filter") + " · Esc " + Translation.tr("Close")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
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
