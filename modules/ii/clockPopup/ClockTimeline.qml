pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * Repeating tasks as lines over eight weeks: when each was finished, how late that was, and when it comes back.
 */
Rectangle {
    id: root
    required property var controller
    property var rows: [] // Those of the controller with a chore
    property bool showProjects: false // The icon of each one's project; otherwise they all belong to one

    readonly property int weeks: 8
    readonly property date today: TaskText.day(Taskwarrior.now)
    readonly property date firstDay: new Date(root.today.getFullYear(), root.today.getMonth(), root.today.getDate() - (root.today.getDay() + 6) % 7 - 21)
    readonly property real trackWidth: Math.min(406, (root.width - 10) * 0.54)
    readonly property real dayWidth: root.trackWidth / (root.weeks * 7)
    readonly property real trackX: root.width - 5 - 9 - 52 - 9 - root.trackWidth // In here
    readonly property int headerHeight: 29
    readonly property int rowHeight: 30
    readonly property int selected: root.rows.findIndex(row => row.task.uuid === root.controller.selectedUuid)

    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection
    clip: true

    function heightFor(count) { return 4 + root.headerHeight + count * root.rowHeight + 5; }
    function dayAt(index) { return new Date(root.firstDay.getFullYear(), root.firstDay.getMonth(), root.firstDay.getDate() + index); }
    function dayIndex(date) { return Math.round((TaskText.day(date) - root.firstDay) / 86400000); }
    // The middle of the day, in the track
    function xOf(date) { return (root.dayIndex(date) + 0.5) * root.dayWidth; }

    function reveal() {
        if (root.selected >= 0)
            list.positionViewAtIndex(root.selected, ListView.Contain);
    }
    onSelectedChanged: Qt.callLater(root.reveal)
    onHeightChanged: Qt.callLater(root.reveal)

    // { x, width, kind }: finished, next, late, started or later; bars are the days something was late
    function marks(chore) {
        const result = [];
        const last = root.weeks * 7;
        const every = Taskwarrior.duration(chore.task.recur);
        const width = every && every.unit !== "month" && every.count === 1 ? Math.min(10, root.dayWidth - 2) : 10; // Daily ones stand close
        const add = (kind, date) => {
            const index = root.dayIndex(date);
            if (index >= 0 && index < last)
                result.push({ kind: kind, x: root.xOf(date) - width / 2, width: width });
        };
        const addBar = (kind, from, to) => {
            const start = Math.max(0, from);
            if (to - start > 1)
                result.push({ kind: kind, x: start, width: to - start });
        };
        for (const round of chore.rounds) {
            if (round.late > 1)
                addBar("wasLate", root.xOf(round.due), root.xOf(round.end) - width / 2);
            add("finished", round.end);
        }
        const isLate = chore.due < root.today;
        if (isLate)
            addBar("late", root.xOf(chore.due) + width / 2, root.xOf(root.today));
        chore.later.forEach(date => add("later", date));
        add(chore.state === "started" ? "started" : isLate ? "next late" : "next", chore.due);
        return result;
    }

    Repeater { // Every other week
        model: root.weeks / 2
        delegate: Rectangle {
            required property int index
            x: root.trackX + (index * 2 + 1) * 7 * root.dayWidth
            y: 4 + root.headerHeight
            width: 7 * root.dayWidth
            height: list.height
            color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.96)
        }
    }
    Rectangle { // Today
        x: root.trackX + root.xOf(root.today) - width / 2
        y: 2 + root.headerHeight
        width: 1.5
        height: list.height + 2
        color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.4)
    }

    Row {
        x: 14
        height: root.headerHeight
        y: 4
        visible: !root.showProjects
        spacing: 7
        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            text: "event_repeat"
            iconSize: 16
            color: Appearance.colors.colPrimary
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: Translation.tr("Repeating")
            font.pixelSize: Appearance.font.pixelSize.smallie
            font.weight: Font.Bold
            color: Appearance.colors.colPrimary
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.rows.length
            font.pixelSize: Appearance.font.pixelSize.smallie
            color: Appearance.colors.colSubtext
        }
    }

    Item { // The first day of each week, and today
        id: axis
        x: root.trackX
        y: 4
        width: root.trackWidth
        height: root.headerHeight
        readonly property real todayStart: todayLabel.x

        Repeater {
            model: root.weeks
            delegate: StyledText {
                id: weekLabel
                required property int index
                readonly property date day: root.dayAt(weekLabel.index * 7)
                x: weekLabel.index * 7 * root.dayWidth + 2
                anchors.verticalCenter: parent.verticalCenter
                visible: weekLabel.index !== 3 || weekLabel.x + weekLabel.implicitWidth < axis.todayStart
                text: Qt.formatDate(weekLabel.day, weekLabel.index === 0 || weekLabel.day.getDate() < 8 ? "d MMM" : "d")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
        StyledText {
            id: todayLabel
            x: root.xOf(root.today) - width / 2
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.formatDate(root.today, root.today.getDate() < 8 && root.today.getDay() > 0 && root.today.getDay() < 5 ? "d MMM" : "d")
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Bold
            color: Appearance.colors.colPrimary
        }
    }

    StyledListView {
        id: list
        objectName: "clockTimelineList"
        anchors { fill: parent; margins: 5; topMargin: 4 + root.headerHeight }
        clip: true
        focus: false
        keyNavigationEnabled: false
        animateAppearance: false
        animateRemove: false
        spacing: 0
        interactive: contentHeight > height
        model: root.rows
        delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            readonly property var chore: row.modelData.chore
            readonly property color accent: TaskText.projectColor(row.chore.task.project)
            readonly property bool isSelected: row.index === root.selected
            readonly property bool isLanded: root.controller.landed?.uuid === row.chore.task.uuid
            width: list.width
            height: root.rowHeight
            radius: Appearance.rounding.verysmall
            color: row.isLanded ? ColorUtils.transparentize(row.accent, 0.8)
                : !row.isSelected && rowMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"

            SelectionHighlight {
                visible: row.isSelected
                focused: !root.controller.picking && !root.controller.formMode
            }
            MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.controller.clickTask(row.chore.task)
            }

            RowLayout {
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; leftMargin: 8 }
                width: root.trackX - 5 - 8 - 9
                spacing: 9
                opacity: Taskwarrior.pendingStates[row.chore.task.uuid] ? 0.5 : 1

                TaskStateBox {
                    standing: row.chore.state
                    clickable: !row.chore.locked
                    onClicked: {
                        root.controller.clickTask(row.chore.task);
                        root.controller.actOnSelected(true);
                    }
                }
                ProjectIcon {
                    visible: root.showProjects
                    project: row.chore.task.project || ""
                }
                StyledText {
                    Layout.fillWidth: true
                    text: StringUtils.highlightMatch(row.chore.task.description, root.controller.searchQuery, Appearance.colors.colPrimary)
                    textFormat: Text.StyledText
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    color: Appearance.colors.colOnLayer0
                    opacity: row.chore.state === "done" && !row.isSelected ? 0.75 : 1
                }
            }

            Item {
                x: root.trackX - 5
                width: root.trackWidth
                height: parent.height
                Repeater {
                    model: root.marks(row.chore)
                    delegate: Rectangle {
                        id: mark
                        required property var modelData
                        readonly property string kind: mark.modelData.kind
                        readonly property bool isBar: mark.kind === "late" || mark.kind === "wasLate"
                        readonly property bool filled: mark.isBar || mark.kind === "finished" || mark.kind === "started"
                        readonly property color ink: mark.kind === "started" ? Appearance.colors.colPrimary
                            : mark.isBar || mark.kind === "next late" ? Appearance.colors.colError : row.accent
                        x: mark.modelData.x
                        y: (root.rowHeight - height) / 2
                        width: mark.modelData.width
                        height: mark.isBar ? 3 : 10
                        radius: mark.isBar ? 1.5 : 3
                        color: mark.filled ? mark.ink : "transparent"
                        border.width: mark.filled ? 0 : mark.kind === "later" ? 1.5 : 2
                        border.color: mark.ink
                        opacity: mark.kind === "finished" ? 0.62 : mark.kind === "wasLate" ? 0.5
                            : mark.kind === "later" ? (row.isSelected ? 0.75 : 0.38) : 1
                    }
                }
                MaterialSymbol { // It comes back after these weeks
                    anchors { right: parent.right; rightMargin: -5; verticalCenter: parent.verticalCenter }
                    visible: root.dayIndex(row.chore.due) >= root.weeks * 7
                    text: "chevron_right"
                    iconSize: 16
                    color: row.accent
                }
            }

            StyledText {
                anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                text: TaskText.roundText(row.chore.due)
                font.pixelSize: Appearance.font.pixelSize.smallie
                font.weight: row.isLanded ? Font.Bold : Font.Normal
                color: row.isLanded ? row.accent : row.chore.due < root.today ? Appearance.colors.colError
                    : row.chore.state === "started" ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            }
        }
        StyledText {
            anchors.centerIn: parent
            visible: root.rows.length === 0
            text: Translation.tr("No matching tasks")
            color: Appearance.colors.colSubtext
        }
    }
}
