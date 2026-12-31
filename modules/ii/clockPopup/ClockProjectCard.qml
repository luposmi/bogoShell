pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * What is next in the project under the cursor of the project list, as much as fits.
 */
Rectangle {
    id: root
    required property var controller
    readonly property var tasks: root.controller.taskRows.map(row => row.task)
        .sort((a, b) => Taskwarrior.compareDue(a, b))

    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection

    SectionTint {
        visible: Boolean(root.controller.pickMatch)
        radius: root.radius
        accent: icon.accent
    }
    ColumnLayout {
        anchors { fill: parent; margins: 14; bottomMargin: 10 }
        visible: Boolean(root.controller.pickMatch)
        spacing: 9

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ProjectIcon {
                id: icon
                project: root.controller.pickMatch
            }
            StyledText {
                Layout.fillWidth: true
                text: root.controller.pickMatch
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smallie
                color: icon.accent
            }
        }
        Column {
            id: column
            Layout.fillWidth: true
            Layout.fillHeight: true
            Repeater {
                model: root.tasks.slice(0, Math.floor(column.height / 27))
                delegate: RowLayout {
                    id: row
                    required property var modelData
                    width: column.width
                    height: 27
                    spacing: 9
                    StyledText {
                        Layout.fillWidth: true
                        text: row.modelData.description
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: Appearance.colors.colOnLayer0
                    }
                    StyledText {
                        text: TaskText.shortText(row.modelData.due, true)
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: row.modelData.start ? Appearance.colors.colPrimary
                            : row.modelData.isOverdue ? Appearance.colors.colError : Appearance.colors.colSubtext
                    }
                }
            }
        }
    }
}
