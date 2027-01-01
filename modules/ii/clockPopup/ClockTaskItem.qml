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
    required property string dueText
    property bool selected: false
    property bool focused: true // False while the keyboard is in the task's fields
    property bool ofDay: false // Belongs to the day under the calendar's cursor
    property bool landed: false // Just pushed back to this place
    property bool dependsPickerMode: false
    property bool dependsChecked: false
    property bool finishedMode: false
    property string searchQuery: ""
    property string shownProject: "" // If all tasks are of one project, the box shows where they stand instead
    property string standing: "open" // For the box
    property string pendingState: ""
    property bool showUrgencySpine: false
    property bool spineFirst: false
    property bool spineLast: false
    property bool cliffAbove: false
    property bool cliffBelow: false
    property color spineTopColor: "transparent"
    property color spineBottomColor: "transparent"
    property bool urgencyLens: false
    property real urgencyNorm: 0
    property color urgencyColor: Appearance.colors.colSubtext
    signal selectedByPointer()
    signal completeRequested()
    signal restoreRequested()
    signal toggleStartRequested()
    readonly property string pendingLabel: pendingState === "finishing" ? Translation.tr("Finishing…")
        : pendingState === "starting" ? Translation.tr("Starting…")
        : pendingState === "stopping" ? Translation.tr("Stopping…")
        : pendingState === "postponing" ? Translation.tr("Pushing back…")
        : pendingState === "saving" ? Translation.tr("Saving…")
        : pendingState === "restoring" ? Translation.tr("Restoring…")
        : pendingState === "undoing" ? Translation.tr("Undoing…") : ""

    implicitHeight: 30
    radius: Appearance.rounding.verysmall
    color: root.landed ? ColorUtils.transparentize(icon.accent, 0.8)
        : !root.selected && (rowMouse.containsMouse || actionsHover.hovered) ? Appearance.colors.colLayer1Hover : "transparent"

    function highlightedText(value) {
        return StringUtils.highlightMatch(String(value || ""), root.searchQuery, Appearance.colors.colPrimary);
    }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.selectedByPointer()
    }

    Item {
        id: urgencyBar
        visible: root.urgencyLens && !root.finishedMode && !root.dependsPickerMode && root.urgencyNorm > 0
        z: -0.6
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        width: Math.max(4, Math.round(parent.width * root.urgencyNorm))
        height: parent.height - 3

        Rectangle {
            anchors.fill: parent
            radius: Appearance.rounding.verysmall
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: ColorUtils.transparentize(root.urgencyColor, 0.87) }
                GradientStop { position: 1.0; color: ColorUtils.transparentize(root.urgencyColor, 0.77) }
            }
        }
        Rectangle {
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                leftMargin: Math.min(3, Math.floor(parent.width / 4))
                rightMargin: Math.min(3, Math.floor(parent.width / 4))
            }
            height: 1.5
            radius: 0.75
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: ColorUtils.transparentize(root.urgencyColor, 0.55) }
                GradientStop { position: 1.0; color: ColorUtils.transparentize(root.urgencyColor, 0.20) }
            }
        }
    }

    SectionTint {
        visible: root.ofDay && !root.selected && !root.landed
        z: -0.5
        radius: root.radius
        accent: Appearance.colors.colPrimary
        fromLeft: true
        strength: 0.14
        endStrength: 0.03
        reach: width
    }

    SelectionHighlight {
        visible: root.selected
        focused: root.focused || root.ofDay
    }

    RowLayout {
        id: content
        anchors {
            fill: parent
            leftMargin: 8
            rightMargin: urgencySpine.visible ? 13 : 9
        }
        spacing: 9

        ProjectIcon {
            id: icon
            visible: !root.dependsPickerMode && !root.shownProject
            project: root.task.project || ""
        }
        TaskStateBox {
            visible: !root.dependsPickerMode && Boolean(root.shownProject)
            standing: root.standing
            onClicked: { root.selectedByPointer(); root.completeRequested(); }
        }
        MaterialSymbol {
            visible: root.dependsPickerMode
            Layout.preferredWidth: 22
            horizontalAlignment: Text.AlignHCenter
            text: root.dependsChecked ? "check_box" : "check_box_outline_blank"
            iconSize: 18
            color: root.dependsChecked ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 6
            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.maximumWidth: Math.ceil(implicitWidth)
                text: root.highlightedText(root.task.description)
                textFormat: Text.StyledText
                color: Appearance.colors.colOnLayer0
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            MaterialSymbol { // One chevron for low, two for medium, three for high
                readonly property int level: ["L", "M", "H"].indexOf(root.task.priority) + 1
                visible: level > 0
                text: "stat_" + Math.max(1, level)
                iconSize: 15
                color: Appearance.colors.colSubtext
            }
            MaterialSymbol {
                visible: Boolean(root.task.recur)
                text: "repeat"
                iconSize: 13
                color: Appearance.colors.colSubtext
            }
            Item { Layout.fillWidth: true }
        }
        StyledText {
            visible: Boolean(root.shownProject) && Boolean(text) && !actions.visible
            text: root.shownProject ? (root.task.project || "").slice(root.shownProject.length + 1) : ""
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: icon.accent
        }
        StyledText {
            visible: Boolean(root.pendingState)
            text: root.pendingLabel
            color: Appearance.colors.colPrimary
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        RowLayout {
            id: actions
            spacing: 2
            visible: !root.dependsPickerMode && !root.pendingState
                && ((root.selected && root.focused) || rowMouse.containsMouse || actionsHover.hovered)
            HoverHandler { id: actionsHover }
            Rectangle {
                visible: !root.finishedMode
                implicitWidth: 22
                implicitHeight: 22
                radius: Appearance.rounding.verysmall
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
            Rectangle {
                implicitWidth: 22
                implicitHeight: 22
                radius: Appearance.rounding.verysmall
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
        StyledText {
            visible: Boolean(root.dueText)
            text: root.dueText
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smallie
            font.weight: root.landed ? Font.Bold : Font.Normal
            color: root.landed ? icon.accent
                : !root.finishedMode && root.task.isOverdue ? Appearance.colors.colError : Appearance.colors.colSubtext
        }
    }

    Rectangle {
        id: urgencySpine
        visible: root.showUrgencySpine && !root.urgencyLens && !root.finishedMode && !root.dependsPickerMode
        anchors {
            right: parent.right
            rightMargin: 2
            top: parent.top
            bottom: parent.bottom
            topMargin: root.spineFirst ? 4 : root.cliffAbove ? 1.5 : 0
            bottomMargin: root.spineLast ? 4 : root.cliffBelow ? 1.5 : 0
        }
        width: 3
        topLeftRadius: root.spineFirst || root.cliffAbove ? 1.5 : 0
        topRightRadius: topLeftRadius
        bottomLeftRadius: root.spineLast || root.cliffBelow ? 1.5 : 0
        bottomRightRadius: bottomLeftRadius
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: root.spineTopColor }
            GradientStop { position: 1.0; color: root.spineBottomColor }
        }
    }
}
