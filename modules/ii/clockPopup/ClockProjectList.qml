pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * The projects with open tasks, sub-projects below theirs, while one is looked for with "/".
 */
Rectangle {
    id: root
    required property var controller
    readonly property var entries: root.controller.projectEntries

    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection

    StyledListView {
        id: list
        anchors { fill: parent; margins: 5 }
        clip: true
        focus: false
        keyNavigationEnabled: false
        animateAppearance: false
        animateRemove: false
        spacing: 0
        model: root.controller.pickText ? [] : root.entries
        currentIndex: root.controller.pickIndex
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            width: list.width
            implicitHeight: 30
            radius: Appearance.rounding.verysmall
            color: row.index !== root.controller.pickIndex && rowMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"

            SelectionHighlight { visible: row.index === root.controller.pickIndex }
            MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.controller.openProject(row.modelData.name)
            }
            RowLayout {
                anchors { fill: parent; leftMargin: 8; rightMargin: 9 }
                spacing: 9
                ProjectIcon {
                    opacity: row.modelData.parent ? 0 : 1 // Keeps the names in line
                    project: row.modelData.name
                }
                StyledText {
                    Layout.maximumWidth: 260
                    text: row.modelData.parent ? row.modelData.name.slice(row.modelData.parent.length + 1) : row.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    Layout.fillWidth: true
                    text: row.modelData.count
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    text: TaskText.shortText(row.modelData.due, true)
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    color: row.modelData.late ? Appearance.colors.colError : Appearance.colors.colSubtext
                }
            }
        }
    }
    StyledText {
        anchors.centerIn: parent
        visible: list.count === 0
        text: root.controller.pickText ? Translation.tr("No matching project") : Translation.tr("No projects")
        color: Appearance.colors.colSubtext
    }
}
