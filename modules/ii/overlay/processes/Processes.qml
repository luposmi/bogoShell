pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.overlay
import "process_groups.js" as ProcessGroups

/**
 * Task killer: the user's processes grouped by window (a window's process and its descendants)
 * and sorted by CPU or memory use. d d ends the selected entry (SIGTERM), D D kills it (SIGKILL);
 * the compositor, this shell and session services are protected. / searches; Enter in the search keeps
 * the filter and goes back to the list, Esc clears it.
 */
StyledOverlayWidget {
    id: root
    minimumWidth: 360
    minimumHeight: 260

    property list<var> allGroups: [] // Sorted, unfiltered
    property list<var> groups: [] // Shown: matching the search, the first 40
    property string search: ""
    property bool searching: false // The search field has the keyboard
    property string selectedKey: ""
    readonly property int selectedIndex: Math.max(0, root.groups.findIndex(g => g.key === root.selectedKey))
    readonly property var selected: root.groups[root.selectedIndex] ?? null
    property string armedSignal: "" // "TERM" or "KILL" after the first d or D
    property string status: ""
    readonly property string sortBy: Persistent.states.overlay.processes.sortBy
    closeBlocker: root.armedSignal ? Translation.tr("Confirm or cancel ending %1 first").arg(root.selected?.name ?? "") : ""

    keyHints: root.searching ? [
        { keys: ["↑", "↓"], label: Translation.tr("Select") },
        { keys: ["↵"], label: Translation.tr("Keep filter") },
        { keys: ["Esc"], label: Translation.tr("Clear search") },
    ] : root.armedSignal ? [
        { keys: [root.armedSignal === "KILL" ? "D" : "d"], label: Translation.tr("Confirm") },
        { keys: ["Esc"], label: Translation.tr("Cancel") },
    ] : [
        { keys: ["/"], label: root.search ? Translation.tr("Edit search") : Translation.tr("Search") },
        ...(root.search ? [{ keys: ["Esc"], label: Translation.tr("Clear search") }] : []),
        { keys: ["j", "k"], label: Translation.tr("Select") },
        { keys: ["↵"], label: Translation.tr("Go to window") },
        { keys: ["d", "d"], label: Translation.tr("End") },
        { keys: ["D", "D"], label: Translation.tr("Kill") },
        { keys: ["s"], label: Translation.tr("Sort by CPU/memory") },
        { keys: ["a"], label: Translation.tr("Active window") },
    ]

    function select(index) {
        if (root.groups.length === 0)
            return;
        const clamped = Math.max(0, Math.min(index, root.groups.length - 1));
        root.selectedKey = root.groups[clamped].key;
        root.armedSignal = "";
        list.positionViewAtIndex(clamped, ListView.Contain);
    }

    function endSelected(signalName) {
        const entry = root.selected;
        if (!entry)
            return;
        if (entry.protected) {
            root.status = Translation.tr("%1 is protected").arg(entry.name);
            return;
        }
        Quickshell.execDetached(["kill", `-${signalName}`, String(entry.pid)]);
        root.status = (signalName === "KILL" ? Translation.tr("Killed %1 (%2)") : Translation.tr("Asked %1 (%2) to end")).arg(entry.name).arg(entry.pid);
        refreshSoon.restart();
    }

    function startSearch() {
        root.armedSignal = "";
        root.searching = true;
        searchInput.forceActiveFocus();
    }
    function setSearch(text) {
        searchInput.text = text;
    }
    function endSearch(keepFilter) {
        root.searching = false;
        if (!keepFilter)
            searchInput.text = "";
        OverlayContext.requestKeyFocus();
    }
    onSearchChanged: {
        root.selectedKey = ""; // The best match
        root.regroup();
    }
    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            root.armedSignal = "";
            if (!GlobalStates.overlayOpen) {
                root.searching = false;
                searchInput.text = "";
            }
        }
    }

    onKeyPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
            return;
        const shift = event.modifiers & Qt.ShiftModifier;
        if (root.armedSignal && event.key === Qt.Key_Escape) {
            root.armedSignal = "";
            root.status = "";
        } else if (root.search && event.key === Qt.Key_Escape) {
            root.endSearch(false);
        } else if (event.key === Qt.Key_Slash) {
            root.startSearch();
        } else if (event.key === Qt.Key_D) {
            const wanted = shift ? "KILL" : "TERM";
            if (root.armedSignal === wanted) {
                root.armedSignal = "";
                root.endSelected(wanted);
            } else if (root.selected?.protected) {
                root.status = Translation.tr("%1 is protected").arg(root.selected.name);
            } else {
                root.armedSignal = wanted;
                root.status = "";
            }
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
            root.select(root.selectedIndex + 1);
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            root.select(root.selectedIndex - 1);
        } else if (event.key === Qt.Key_S && !shift) {
            Persistent.states.overlay.processes.sortBy = root.sortBy === "cpu" ? "memory" : "cpu";
            root.regroup();
        } else if (event.key === Qt.Key_A && !shift) {
            const active = (HyprlandData.windowList ?? []).find(w => w.focusHistoryID === 0);
            const index = root.groups.findIndex(g => active && g.pid === active.pid);
            if (index >= 0)
                root.select(index);
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && root.selected?.address) {
            WindowFocus.focusAfterClose(root.selected.address, "quickshell:overlay");
            GlobalStates.overlayOpen = false;
        } else {
            return;
        }
        event.accepted = true;
    }

    property var parsed: null
    function regroup() {
        if (!root.parsed)
            return;
        root.allGroups = ProcessGroups.group(root.parsed, HyprlandData.windowList ?? [], root.sortBy);
        root.groups = ProcessGroups.filter(root.allGroups, root.search).slice(0, 40);
        if (!root.groups.some(g => g.key === root.selectedKey))
            root.selectedKey = root.groups[0]?.key ?? "";
    }

    Connections { // Windows opened or closed, or the window list arrived after the processes
        target: HyprlandData
        function onWindowListChanged() {
            root.regroup();
        }
    }

    // Poll while visible: two top frames one second apart give the current CPU use
    Timer {
        running: root.visible
        interval: 3000
        repeat: true
        triggeredOnStart: true
        onTriggered: probe.running = true
    }
    Timer {
        id: refreshSoon
        interval: 600
        onTriggered: probe.running = true
    }
    Process {
        id: probe
        command: ["sh", "-c", 'ps -u "$(id -u)" -o pid=,ppid=,comm=; echo "--- $$"; exec top -b -n 2 -d 1 -e k -w 512 -u "$(id -u)" -o %CPU']
        environment: ({ LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                root.parsed = ProcessGroups.parse(text);
                root.regroup();
            }
        }
    }

    function memory(kib) {
        return kib >= 1024 * 1024 ? `${(kib / 1024 / 1024).toFixed(1)} GB` : `${Math.round(kib / 1024)} MB`;
    }

    contentItem: OverlayBackground {
        radius: root.contentRadius
        property real padding: 6
        ColumnLayout {
            anchors {
                fill: parent
                margins: parent.padding
            }
            spacing: 4

            Rectangle { // Search
                Layout.fillWidth: true
                implicitHeight: 30
                radius: Appearance.rounding.verysmall
                color: Appearance.colors.colMenuChromeOverlay
                border.width: root.searching ? 1 : 0
                border.color: Appearance.colors.colPrimary
                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 6
                    MaterialSymbol {
                        text: "search"
                        iconSize: 18
                        color: root.search ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: searchInput.text.length === 0
                            text: root.searching ? Translation.tr("Name, window title or pid") : Translation.tr("/ to search")
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                        StyledTextInput {
                            id: searchInput
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            clip: true
                            onTextChanged: root.search = text.trim()
                            onActiveFocusChanged: if (activeFocus) root.searching = true
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    root.endSearch(false);
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    root.endSearch(true);
                                } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier))) {
                                    root.select(root.selectedIndex + 1);
                                } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier))) {
                                    root.select(root.selectedIndex - 1);
                                } else {
                                    return;
                                }
                                event.accepted = true;
                            }
                        }
                    }
                    StyledText {
                        visible: root.search !== ""
                        text: Translation.tr("%1 of %2").arg(root.groups.length).arg(root.allGroups.length)
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
            }

            RowLayout { // Column titles
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                spacing: 8
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("App or process")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.preferredWidth: 56
                    horizontalAlignment: Text.AlignRight
                    text: Translation.tr("CPU") + (root.sortBy === "cpu" ? " ▾" : "")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: root.sortBy === "cpu" ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.preferredWidth: 72
                    horizontalAlignment: Text.AlignRight
                    text: Translation.tr("Memory") + (root.sortBy === "memory" ? " ▾" : "")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: root.sortBy === "memory" ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 1
                model: root.groups
                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool isSelected: index === root.selectedIndex
                    readonly property bool armed: isSelected && root.armedSignal !== ""
                    width: ListView.view.width
                    implicitHeight: 34
                    radius: Appearance.rounding.verysmall
                    color: "transparent"

                    SelectionHighlight {
                        visible: row.isSelected
                        focused: root.keyboardFocused
                        accent: row.armed ? Appearance.colors.colError : Appearance.colors.colPrimary
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.select(row.index)
                        onDoubleClicked: if (row.modelData.address) {
                            WindowFocus.focusAfterClose(row.modelData.address, "quickshell:overlay");
                            GlobalStates.overlayOpen = false;
                        }
                    }

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: 8
                            rightMargin: 8
                        }
                        spacing: 8
                        Item {
                            implicitWidth: 20
                            implicitHeight: 20
                            Image {
                                anchors.fill: parent
                                visible: row.modelData.windowClass !== ""
                                sourceSize: Qt.size(20, 20)
                                source: row.modelData.windowClass ? Quickshell.iconPath(AppSearch.guessIcon(row.modelData.windowClass), "image-missing") : ""
                            }
                            MaterialSymbol {
                                anchors.centerIn: parent
                                visible: row.modelData.windowClass === ""
                                text: row.modelData.protected ? "lock" : "memory"
                                iconSize: 18
                                color: Appearance.colors.colSubtext
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: row.armed
                                ? (root.armedSignal === "KILL" ? Translation.tr("D again: kill %1") : Translation.tr("d again: end %1")).arg(row.modelData.name)
                                : row.modelData.name + (row.modelData.count > 1 ? `  ·  ${row.modelData.count}` : "")
                                    + (row.modelData.title ? `  ·  ${row.modelData.title}` : "")
                            color: row.armed ? Appearance.colors.colError : Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            Layout.preferredWidth: 56
                            horizontalAlignment: Text.AlignRight
                            text: `${row.modelData.cpu.toFixed(1)}%`
                            font.family: Appearance.font.family.numbers
                            color: row.armed ? Appearance.colors.colError : Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            Layout.preferredWidth: 72
                            horizontalAlignment: Text.AlignRight
                            text: root.memory(row.modelData.rss)
                            font.family: Appearance.font.family.numbers
                            color: row.armed ? Appearance.colors.colError : Appearance.colors.colOnLayer1
                        }
                    }
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                visible: root.groups.length === 0 && root.parsed !== null
                text: root.search ? Translation.tr("Nothing matches “%1”").arg(root.search) : ""
                color: Appearance.colors.colSubtext
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                visible: text !== ""
                text: root.status
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
    }
}
