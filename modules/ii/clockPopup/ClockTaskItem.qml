pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root
    required property var task
    required property var columns
    required property string dueText
    property bool showTags: false
    property bool selected: false
    property bool dependsPickerMode: false
    property bool dependsChecked: false
    property bool finishedMode: false
    property string searchQuery: ""
    property string pendingState: ""
    signal selectedByPointer()
    signal completeRequested()
    signal restoreRequested()
    signal toggleStartRequested()
    readonly property string pendingLabel: pendingState === "finishing" ? Translation.tr("Finishing…")
        : pendingState === "starting" ? Translation.tr("Starting…")
        : pendingState === "stopping" ? Translation.tr("Stopping…")
        : pendingState === "postponing" ? Translation.tr("Pushing back…")
        : pendingState === "restoring" ? Translation.tr("Restoring…")
        : pendingState === "undoing" ? Translation.tr("Undoing…") : ""

    implicitHeight: content.implicitHeight + 8
    radius: Appearance.rounding.small
    color: selected ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84)
        : rowMouse.containsMouse || actionsHover.hovered ? Appearance.colors.colLayer1Hover : "transparent"
    ToolTip.visible: rowMouse.containsMouse && !actionsHover.hovered
    ToolTip.delay: 600
    ToolTip.text: [root.task.description, root.task.project, (root.task.tags || []).map(tag => "#" + tag).join(" "),
        root.finishedMode
            ? ((root.task.end || root.task.modified) ? Translation.tr("Finished") + ": " + Qt.formatDateTime(Taskwarrior.parseTaskDate(root.task.end || root.task.modified), "ddd, d MMM yyyy HH:mm") : "")
            : (root.task.due ? Qt.formatDateTime(Taskwarrior.parseTaskDate(root.task.due), "ddd, d MMM yyyy HH:mm") : ""),
        !root.finishedMode && root.task.isOverdue ? Translation.tr("Overdue") : "", root.pendingLabel].filter(value => value).join("\n")

    function highlightedText(value) {
        const text = String(value || "");
        const indices = [];
        let normalized = "";
        for (let i = 0; i < text.length; ++i) {
            if (!/\s/.test(text[i])) {
                normalized += text[i].toLowerCase();
                indices.push(i);
            }
        }
        const pos = root.searchQuery ? normalized.indexOf(root.searchQuery) : -1;
        if (pos === -1)
            return StringUtils.escapeHtml(text);
        const start = indices[pos];
        const end = indices[pos + root.searchQuery.length - 1] + 1;
        return StringUtils.escapeHtml(text.slice(0, start))
            + '<font color="' + Appearance.colors.colPrimaryContainer + '"><b><u>'
            + StringUtils.escapeHtml(text.slice(start, end)) + '</u></b></font>'
            + StringUtils.escapeHtml(text.slice(end));
    }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.selectedByPointer()
    }

    Rectangle {
        visible: root.selected
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: 3; bottomMargin: 3 }
        width: 3
        radius: 2
        color: Appearance.colors.colPrimaryContainer
    }

    RowLayout {
        id: content
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 8; rightMargin: 8; topMargin: 4 }
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 6
            MaterialSymbol {
                visible: root.dependsPickerMode
                text: root.dependsChecked ? "check_box" : "check_box_outline_blank"
                iconSize: 16
                color: root.dependsChecked ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            }
            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.highlightedText(root.task.description)
                textFormat: Text.StyledText
                font.weight: root.selected ? Font.Bold : Font.Normal
                color: Appearance.colors.colOnLayer0
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            StyledText {
                visible: Boolean(root.pendingState)
                text: root.pendingLabel
                textFormat: Text.PlainText
                color: Appearance.colors.colPrimary
                font.pixelSize: Appearance.font.pixelSize.smaller
            }
        }
        ClockTaskColumn {
            columnWidth: root.columns.project
            text: root.highlightedText(root.task.project)
            textFormat: Text.StyledText
            color: Appearance.colors.colPrimary
        }
        ClockTaskColumn {
            columnWidth: root.columns.due
            text: root.dueText
            horizontalAlignment: Text.AlignRight
            color: !root.finishedMode && root.task.isOverdue ? Appearance.colors.colError : Appearance.colors.colSubtext
        }
        ClockTaskColumn {
            visible: root.showTags
            columnWidth: root.columns.tags
            text: (root.task.tags || []).map(tag => "#" + tag).join(" ")
        }
        ClockTaskColumn {
            columnWidth: root.columns.urgency
            text: (Number(root.task.urgency) || 0).toFixed(1)
            horizontalAlignment: Text.AlignRight
        }
        RowLayout {
            id: actions
            Layout.minimumWidth: root.columns.actions
            Layout.maximumWidth: root.columns.actions
            spacing: 2
            opacity: !root.dependsPickerMode && (root.selected || rowMouse.containsMouse || actionsHover.hovered) ? 1 : 0
            enabled: opacity > 0 && !root.pendingState
            HoverHandler { id: actionsHover }
            Rectangle {
                visible: !root.finishedMode
                implicitWidth: 22
                implicitHeight: 22
                radius: Appearance.rounding.small
                color: startMouse.pressed ? Appearance.colors.colLayer1Active
                    : startMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                ToolTip.visible: startMouse.containsMouse
                ToolTip.text: root.task.start ? Translation.tr("Stop task") : Translation.tr("Start task")
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.task.start ? "stop" : "play_arrow"
                    iconSize: 18
                    color: Appearance.colors.colPrimary
                }
                MouseArea {
                    id: startMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.selectedByPointer(); root.toggleStartRequested(); }
                }
            }
            Item {
                visible: root.finishedMode
                implicitWidth: 22
                implicitHeight: 22
            }
            Rectangle {
                implicitWidth: 22
                implicitHeight: 22
                radius: Appearance.rounding.small
                color: doneMouse.pressed ? Appearance.colors.colLayer1Active
                    : doneMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                ToolTip.visible: doneMouse.containsMouse
                ToolTip.text: root.finishedMode ? Translation.tr("Restore task") : Translation.tr("Complete task")
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.finishedMode ? "undo" : "check_circle"
                    iconSize: 18
                    color: Appearance.colors.colPrimary
                }
                MouseArea {
                    id: doneMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.selectedByPointer();
                        root.finishedMode ? root.restoreRequested() : root.completeRequested();
                    }
                }
            }
        }
    }
}
