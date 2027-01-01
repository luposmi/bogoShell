pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * Everything known about the task under the cursor, or about the only one of the calendar's day. Above it a box while the task is pushed back,
 * and right after that where it landed.
 */
Rectangle {
    id: root
    required property var controller
    readonly property var task: root.controller.calendarDay ? root.controller.dayTask : root.controller.selectedTask
    readonly property bool finished: root.controller.finishedMode
    readonly property var landed: root.controller.calendarDay ? null : root.controller.landed
    readonly property bool postponing: root.controller.field === "postpone"
    property bool wide: false // Two columns, across the menu
    // For repeating tasks: the entry of the overview, or in a list, where each round has its own row, that of its series
    readonly property var row: root.controller.taskRows.find(row => row.task.uuid === root.task?.uuid) ?? null
    readonly property var chore: root.row?.chore ?? Taskwarrior.chores.find(chore => chore.uuid === root.task?.parent) ?? null
    readonly property var rounds: Taskwarrior.history[root.row?.chore?.uuid ?? root.task?.parent ?? ""] ?? []
    readonly property var lastRound: root.rounds[root.rounds.length - 1] ?? null
    // In two columns the last date is in the first one, and other details come before the rest
    readonly property bool showRounds: root.lastRound !== null && !(root.wide && root.otherLines.length + root.notes.length > 0)
    readonly property var date: Taskwarrior.parseTaskDate(root.finished ? root.task?.end || root.task?.modified : root.row?.chore ? root.row.chore.due.toISOString() : root.task?.due)
    readonly property bool isLate: !root.finished && TaskText.isValid(root.date) && TaskText.daysFromToday(root.date) < 0
    readonly property bool showProject: Boolean(root.task?.project) && root.task.project !== root.controller.shownProject
    readonly property var notes: root.task?.annotations ?? []
    readonly property var mainLines: root.task ? root.linesAboutTime() : []
    readonly property var otherLines: root.task ? root.linesAboutOthers() : []

    function dim(text) { return `<font color="${Appearance.colors.colSubtext}">${StringUtils.escapeHtml(text)}</font>`; }
    function dayText(date) { return TaskText.dateText(TaskText.day(date)); }

    function linesAboutTime() {
        const task = root.task;
        const lines = [];
        const add = (icon, text, note) => lines.push({ icon: icon, text: StringUtils.escapeHtml(text) + (note ? "&nbsp; " + root.dim(note) : "") });
        const addDate = (icon, words, stamp) => {
            const date = Taskwarrior.parseTaskDate(stamp);
            if (TaskText.isValid(date))
                add(icon, words.arg(TaskText.daysFromToday(date) === 0 ? (Translation.tr("today") + " " + TaskText.timeText(date)).trim() : TaskText.dateText(date)));
        };
        if (!root.showProject && task.priority)
            add("stat_" + (["L", "M", "H"].indexOf(task.priority) + 1), Translation.tr("%1 priority").arg(TaskText.priorityText(task.priority)));
        if (root.finished)
            addDate("event", Translation.tr("due %1"), task.due);
        if (!root.finished && (root.row?.chore?.missed ?? 0) > 1)
            add("event_busy", Translation.tr("%1 rounds missed").arg(root.row.chore.missed));
        if (task.recur) {
            const next = root.row?.chore ? root.row.chore.later[0] : Taskwarrior.nextInstance(task);
            add("repeat", TaskText.repeatText(task.recur), !root.finished && TaskText.isValid(next) ? Translation.tr("then %1").arg(Qt.formatDate(next, "d MMM")) : "");
        }
        addDate("play_arrow", Translation.tr("started %1"), task.start);
        addDate("hourglass_bottom", Translation.tr("until %1"), task.until);
        addDate("event_upcoming", Translation.tr("scheduled %1"), task.scheduled);
        if (root.wide && root.lastRound)
            add("check", root.dayText(root.lastRound.end), TaskText.relativeText(root.lastRound.end));
        return lines;
    }

    function linesAboutOthers() {
        const lines = [];
        const add = (icon, before, text) => lines.push({ icon: icon, text: (before ? root.dim(before) + "&nbsp; " : "") + StringUtils.escapeHtml(text) });
        if (root.task.tags?.length)
            add("sell", "", TaskText.tagsText(root.task.tags));
        TaskText.taskNames(TaskText.dependsOn(root.task)).forEach(name => add("lock", Translation.tr("after"), name));
        TaskText.blockedBy(root.task).forEach(name => add("arrow_forward", Translation.tr("before"), name));
        return lines;
    }

    // If at least half of the rounds were late, the usual delay
    function habit(rounds) {
        const days = rounds.map(round => round.late).sort((a, b) => a - b);
        const usual = days[Math.floor(days.length / 2)];
        return days.filter(late => late > 0).length * 2 < days.length || !usual ? ""
            : usual === 1 ? Translation.tr("mostly 1 day late") : Translation.tr("mostly %1 days late").arg(usual);
    }

    component IconLine: RowLayout {
        id: line
        property string icon: ""
        property string text: ""
        spacing: 9
        MaterialSymbol {
            Layout.alignment: Qt.AlignTop
            text: line.icon
            iconSize: 17
            color: Appearance.colors.colSubtext
        }
        StyledText {
            Layout.fillWidth: true
            text: line.text
            textFormat: Text.StyledText
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smallie
            color: Appearance.colors.colOnLayer0
        }
    }

    readonly property real urgencyValue: Number(root.task?.urgency) || 0
    readonly property real urgencyRatio: {
        const list = Taskwarrior.tasks || [];
        let minU = 0;
        let maxU = 12;
        for (let i = 0; i < list.length; i++) {
            const u = Number(list[i]?.urgency) || 0;
            if (u < minU) minU = u;
            if (u > maxU) maxU = u;
        }
        return Math.max(0, Math.min(1, (root.urgencyValue - minU) / Math.max(1, maxU - minU)));
    }
    readonly property int urgencySegments: root.urgencyValue <= 0 ? 0 : Math.max(1, Math.min(5, Math.ceil(root.urgencyRatio * 5)))
    readonly property color urgencyColor: root.urgencySegments >= 5 ? Appearance.colors.colError
        : root.urgencySegments === 4 ? Appearance.colors.colPaletteOrange
        : root.urgencySegments === 3 ? Appearance.colors.colPaletteYellow
        : Appearance.colors.colSubtext

    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection
    clip: true

    function scrollBy(distance) {
        flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + distance));
    }
    onTaskChanged: flick.contentY = 0

    SectionTint {
        visible: Boolean(root.task?.project)
        radius: root.radius
        accent: TaskText.projectColor(root.task?.project)
    }
    MouseArea {
        anchors.fill: parent
        enabled: Boolean(root.task) && !root.finished && !root.postponing && !root.controller.calendarDay
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.controller.startEdit()
    }

    ColumnLayout {
        anchors { fill: parent; margins: 14; bottomMargin: 11 }
        spacing: 8

        Rectangle { // Pushing back, and where it went
            id: pushBox
            readonly property var pushed: root.postponing ? root.task : root.landed
            readonly property color accent: TaskText.projectColor(pushBox.pushed?.project)
            Layout.fillWidth: true
            Layout.margins: -3
            Layout.bottomMargin: 2
            visible: Boolean(pushBox.pushed)
            implicitHeight: pushColumn.implicitHeight + 18
            radius: Appearance.rounding.verysmall
            color: ColorUtils.transparentize(pushBox.accent, 0.87)

            ColumnLayout {
                id: pushColumn
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialSymbol {
                        text: "subdirectory_arrow_right"
                        iconSize: 16
                        color: pushBox.accent
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: root.postponing ? Translation.tr("Push back")
                            : Translation.tr("Pushed back %1").arg(root.landed?.amount ?? "")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        font.weight: Font.Bold
                        color: pushBox.accent
                    }
                    KeyHint {
                        visible: !root.postponing && Taskwarrior.canUndo
                        key: "u"
                        label: Translation.tr("Undo")
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    text: pushBox.pushed?.description ?? ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer0
                }
                RowLayout {
                    visible: !root.postponing
                    Layout.fillWidth: true
                    spacing: 6
                    StyledText {
                        text: root.landed?.from ? Qt.formatDate(Taskwarrior.parseTaskDate(root.landed.from), "d MMM") + " →" : "→"
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: TaskText.dateText(Taskwarrior.parseTaskDate(root.landed?.to))
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        font.weight: Font.Bold
                        color: pushBox.accent
                    }
                    StyledText {
                        text: Translation.tr("row %1").arg(root.landed ? root.landed.fromRow + " → " + root.landed.toRow : "")
                        visible: (root.landed?.toRow ?? 0) > 0
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: Appearance.colors.colSubtext
                    }
                }
                RowLayout {
                    visible: root.postponing
                    Layout.fillWidth: true
                    spacing: 6
                    ClockTaskInput {
                        id: pushInput
                        controller: root.controller
                        field: "postpone"
                        Layout.preferredWidth: Math.min(150, pushInput.contentWidth + 3)
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: root.controller.input ? root.controller.typedDateText : Translation.tr("1d, 2w, 4h or a date")
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: Appearance.colors.colSubtext
                    }
                }
                StyledText {
                    visible: root.postponing && Boolean(text)
                    Layout.fillWidth: true
                    text: root.controller.inputError
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    color: Appearance.colors.colError
                }
            }
        }

        StyledFlickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            interactive: contentHeight > height
            contentWidth: width
            contentHeight: detailsGrid.implicitHeight

            GridLayout {
                id: detailsGrid
                width: flick.width
                columns: root.wide ? 2 : 1
                columnSpacing: 26
                rowSpacing: 16

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 8
                    visible: Boolean(root.task)

                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.showProject
                        spacing: 8
                        ProjectIcon {
                            id: projectIcon
                            project: root.task?.project ?? ""
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: root.task?.project ?? ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            color: projectIcon.accent
                        }
                        MaterialSymbol {
                            readonly property int level: ["L", "M", "H"].indexOf(root.task?.priority) + 1
                            visible: level > 0
                            text: "stat_" + Math.max(1, level)
                            iconSize: 17
                            color: Appearance.colors.colSubtext
                        }
                        StyledText {
                            visible: Boolean(text)
                            Layout.leftMargin: -4
                            text: TaskText.priorityText(root.task?.priority)
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            color: Appearance.colors.colSubtext
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        visible: !root.postponing // It is in the box above
                        text: root.task?.description ?? ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 5
                        elide: Text.ElideRight
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnLayer0
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: TaskText.isValid(root.date)
                        spacing: 9
                        StyledText {
                            id: dateText
                            text: TaskText.dateText(root.date)
                            font.weight: Font.Bold
                            color: root.isLate ? Appearance.colors.colError : Appearance.colors.colOnLayer0
                        }
                        StyledText {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignBaseline
                            text: root.isLate ? TaskText.lateText(root.date) : TaskText.relativeText(root.date)
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            color: root.isLate ? Appearance.colors.colError : Appearance.colors.colSubtext
                        }
                    }
                    Repeater {
                        model: root.mainLines
                        delegate: IconLine {
                            required property var modelData
                            Layout.fillWidth: true
                            icon: modelData.icon
                            text: modelData.text
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.maximumWidth: root.wide ? 318 : Infinity
                    Layout.alignment: Qt.AlignTop
                    spacing: 16
                    visible: root.showRounds || root.otherLines.length > 0 || root.notes.length > 0

                    ColumnLayout { // When it was done, and how late
                        id: historyColumn
                        readonly property var shown: root.rounds.slice(-8)
                        Layout.fillWidth: true
                        visible: root.showRounds
                        spacing: 7

                        IconLine {
                            Layout.fillWidth: true
                            visible: !root.wide
                            icon: "check"
                            text: root.lastRound ? StringUtils.escapeHtml(root.dayText(root.lastRound.end)) + "&nbsp; " + root.dim(TaskText.relativeText(root.lastRound.end)) : ""
                        }
                        Row {
                            id: strip
                            objectName: "clockTaskRounds"
                            Layout.fillWidth: true
                            Layout.topMargin: 1
                            spacing: 4
                            Repeater {
                                model: historyColumn.shown
                                delegate: Rectangle {
                                    id: round
                                    required property var modelData
                                    readonly property int late: round.modelData.late
                                    readonly property color accent: round.late > 0 ? Appearance.colors.colError : TaskText.projectColor(root.task?.project)
                                    width: (strip.width - 7 * strip.spacing) / 8
                                    height: 24
                                    radius: Appearance.rounding.unsharpenmore
                                    color: ColorUtils.transparentize(round.accent, 0.87)
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        visible: round.late === 0
                                        text: "check"
                                        iconSize: 15
                                        color: round.accent
                                    }
                                    StyledText {
                                        anchors.centerIn: parent
                                        visible: round.late > 0
                                        text: round.late < 100 ? round.late + "d" : Math.floor(round.late / 30) + "m"
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: round.accent
                                    }
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: historyColumn.shown.length > 1
                            StyledText {
                                Layout.fillWidth: true
                                text: historyColumn.shown.length > 0 ? Translation.tr("since %1").arg(Qt.formatDate(historyColumn.shown[0].end, "d MMM")) : ""
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                text: root.habit(historyColumn.shown)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.otherLines.length > 0
                        spacing: 9
                        Repeater {
                            model: root.otherLines
                            delegate: IconLine {
                                required property var modelData
                                Layout.fillWidth: true
                                icon: modelData.icon
                                text: modelData.text
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.notes.length > 0
                        spacing: 6
                        Repeater {
                            model: root.notes
                            delegate: Rectangle {
                                id: note
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: noteText.implicitHeight + 18
                                radius: Appearance.rounding.verysmall
                                color: ColorUtils.transparentize(Appearance.colors.colSubtext, 0.92)
                                StyledText {
                                    id: noteText
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 11; rightMargin: 11 }
                                    text: StringUtils.escapeHtml(note.modelData.description) + "&nbsp; "
                                        + root.dim(Qt.formatDate(Taskwarrior.parseTaskDate(note.modelData.entry), "d\u00a0MMM"))
                                    textFormat: Text.StyledText
                                    wrapMode: Text.Wrap
                                    font.pixelSize: Appearance.font.pixelSize.smallie
                                    color: Appearance.colors.colOnLayer0
                                }
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: Boolean(root.task)
            StyledText {
                Layout.fillWidth: true
                text: root.rounds.length === 1 ? Translation.tr("Done once") : root.rounds.length > 1 ? Translation.tr("Done %1 times").arg(root.rounds.length)
                    : Translation.tr("Created %1").arg(Qt.formatDate(Taskwarrior.parseTaskDate(root.task?.entry), "d MMM"))
                opacity: root.rounds.length > 0 || root.task?.entry ? 1 : 0
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
            Row {
                visible: !root.finished && root.task?.urgency !== undefined
                spacing: 6
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("Urgency")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Repeater {
                        model: 5
                        delegate: Rectangle {
                            required property int index
                            width: 8
                            height: 4
                            radius: 2
                            color: index < root.urgencySegments
                                ? root.urgencyColor
                                : ColorUtils.transparentize(Appearance.colors.colSubtext, 0.78)
                        }
                    }
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.urgencyValue.toFixed(1)
                    font.family: Appearance.font.family.numbers
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: root.urgencySegments >= 3 ? Font.DemiBold : Font.Normal
                    color: root.urgencyColor
                }
            }
        }
    }
}
