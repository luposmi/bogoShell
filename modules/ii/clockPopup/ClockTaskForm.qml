pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * The fields of a task, each opened by its letter: for the task being edited, where every field is
 * saved on its own, and for a new one.
 */
Rectangle {
    id: root
    required property var controller
    readonly property bool isNew: root.controller.formMode === "new"

    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection
    clip: true

    ColumnLayout {
        anchors { fill: parent; margins: 9 }
        spacing: 0

        Repeater {
            model: root.controller.formFields
            delegate: Rectangle {
                id: row
                required property var modelData
                readonly property string field: row.modelData.name
                readonly property bool isName: row.field === "description"
                readonly property bool editing: root.controller.field === row.field
                readonly property string valueText: root.controller.formMode ? root.controller.fieldText(row.field) : ""
                Layout.fillWidth: true
                Layout.bottomMargin: row.isName ? 4 : 0
                implicitHeight: Math.max(row.isName ? 32 : 29, rowContent.implicitHeight + 10)
                radius: Appearance.rounding.verysmall
                color: row.editing ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.88)
                    : rowMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                border.width: row.editing ? 1 : 0
                border.color: Appearance.colors.colPrimary

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!row.editing)
                            root.controller.openField(row.field);
                    }
                }

                RowLayout {
                    id: rowContent
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 6; rightMargin: 6 }
                    spacing: 0

                    StyledText { // Its first letter opens the field
                        Layout.preferredWidth: 88
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: row.isName ? 2 : 0
                        text: `<font color="${Appearance.colors.colPrimary}"><b><u>${row.modelData.label[0]}</u></b></font>${StringUtils.escapeHtml(row.modelData.label.slice(1))}`
                        textFormat: Text.StyledText
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: row.editing || row.valueText ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                    }

                    StyledText { // The value while its field is closed
                        visible: !row.editing
                        Layout.fillWidth: true
                        text: row.valueText || (row.isName ? Translation.tr("Task name…") : Translation.tr("not set"))
                        textFormat: Text.PlainText
                        wrapMode: row.isName ? Text.Wrap : Text.NoWrap
                        maximumLineCount: row.isName ? 3 : 1
                        elide: Text.ElideRight
                        font.pixelSize: row.isName ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.smallie
                        font.weight: row.isName ? Font.Bold : Font.Normal
                        color: !row.valueText ? Appearance.colors.colSubtext
                            : row.field === "project" ? TaskText.projectColor(row.valueText) : Appearance.colors.colOnLayer0
                    }

                    ClockTaskInput {
                        id: input
                        controller: root.controller
                        field: row.field === "priority" ? "" : row.field
                        // Short values leave room for what follows them
                        readonly property bool wide: ["description", "note", "tags"].includes(row.field)
                        visible: row.editing && row.field !== "priority"
                        Layout.fillWidth: input.wide
                        Layout.preferredWidth: input.wide ? -1 : Math.min(130, input.contentWidth + 3)
                        wrapMode: row.isName || row.field === "note" ? TextInput.Wrap : TextInput.NoWrap
                        font.pixelSize: row.isName ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.smallie
                        font.weight: row.isName ? Font.Bold : Font.Normal
                    }
                    StyledText { // What the typed text means, or what was there
                        visible: row.editing && !input.wide
                        Layout.fillWidth: true
                        Layout.leftMargin: row.field === "project" && root.controller.input ? 0 : 4
                        text: root.controller.fieldHint
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }

        Rectangle {
            Layout.fillWidth: true
            visible: Boolean(noticeText.text)
            implicitHeight: noticeText.implicitHeight + 14
            radius: Appearance.rounding.verysmall
            color: ColorUtils.transparentize(root.controller.inputError ? Appearance.colors.colError : Appearance.colors.colSubtext, 0.9)
            StyledText {
                id: noticeText
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                text: root.controller.inputError || root.controller.fieldNotice
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.controller.inputError ? Appearance.colors.colError : Appearance.colors.colSubtext
            }
        }
    }
}
