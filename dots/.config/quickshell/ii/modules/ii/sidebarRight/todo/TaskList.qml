pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

Item {
    id: root
    required property var taskList
    property string emptyPlaceholderIcon
    property string emptyPlaceholderText
    property bool selectionActive: false
    property int selectedIndex: 0
    property int todoListItemSpacing: 5
    property int listBottomPadding: 4
    signal itemSelected(int index)

    function clampSelection() {
        const len = root.taskList ? root.taskList.length : 0;
        if (len <= 0) {
            root.selectedIndex = 0;
        } else if (root.selectedIndex >= len) {
            root.selectedIndex = len - 1;
        } else if (root.selectedIndex < 0) {
            root.selectedIndex = 0;
        }
    }

    function resetSelection() {
        root.selectedIndex = 0;
        if (listView.count > 0)
            listView.positionViewAtBeginning();
    }

    function moveSelection(delta) {
        const len = root.taskList ? root.taskList.length : 0;
        if (len <= 0)
            return false;
        root.selectedIndex = Math.max(0, Math.min(len - 1, root.selectedIndex + delta));
        listView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
        return true;
    }

    function selectedTask() {
        const len = root.taskList ? root.taskList.length : 0;
        if (len <= 0 || root.selectedIndex < 0 || root.selectedIndex >= len)
            return null;
        return root.taskList[root.selectedIndex];
    }

    function pendingLabelFor(uuid) {
        const state = Taskwarrior.pendingStates[uuid] || "";
        if (state === "finishing")
            return Translation.tr("Finishing…");
        if (state === "starting")
            return Translation.tr("Starting…");
        if (state === "stopping")
            return Translation.tr("Stopping…");
        return "";
    }

    onTaskListChanged: root.clampSelection()

    StyledListView {
        id: listView
        anchors.fill: parent
        bottomMargin: root.listBottomPadding
        spacing: root.todoListItemSpacing
        animateAppearance: false
        onCountChanged: root.clampSelection()
        model: ScriptModel {
            values: root.taskList
            objectProp: "uuid"
        }
        delegate: Item {
            id: todoItem
            required property int index
            required property var modelData
            readonly property bool selected: root.selectionActive && index === root.selectedIndex
            readonly property string pendingState: Taskwarrior.pendingStates[modelData.uuid] || ""
            readonly property string pendingLabel: root.pendingLabelFor(modelData.uuid)

            implicitHeight: todoItemRectangle.implicitHeight
            width: ListView.view ? ListView.view.width : 0
            clip: true

            Rectangle {
                id: todoItemRectangle
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                implicitHeight: todoRow.implicitHeight + 16
                color: todoItem.selected
                    ? ColorUtils.mix(Appearance.colors.colPrimary, Appearance.colors.colMenuChromeOverlay, 0.14)
                    : itemMouse.containsMouse
                        ? Appearance.colors.colLayer1Hover
                        : Appearance.colors.colMenuChromeOverlay
                border.width: todoItem.selected ? 1 : 0
                border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.40)
                radius: Appearance.rounding.small

                ToolTip.visible: itemMouse.containsMouse
                ToolTip.delay: 600
                ToolTip.text: [
                    todoItem.modelData.description,
                    todoItem.modelData.project,
                    todoItem.pendingLabel
                ].filter(v => v).join(" · ")

                MouseArea {
                    id: itemMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.selectedIndex = todoItem.index;
                        root.itemSelected(todoItem.index);
                    }
                }

                RowLayout {
                    id: todoRow
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 10
                        rightMargin: 10
                    }
                    spacing: 8

                    StyledText {
                        id: todoContentText
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: todoItem.modelData.description || ""
                        color: Appearance.colors.colOnLayer1
                        font.weight: todoItem.selected ? Font.Medium : Font.Normal
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }

                    StyledText {
                        visible: todoItem.pendingLabel.length > 0
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colPrimary
                        text: todoItem.pendingLabel
                    }

                    StyledText {
                        visible: todoItem.pendingLabel.length === 0 && Boolean(todoItem.modelData.project)
                        Layout.maximumWidth: 110
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colPrimary
                        text: todoItem.modelData.project || ""
                    }
                }
            }
        }
    }

    Item {
        // Placeholder when list is empty
        visible: opacity > 0
        opacity: root.taskList.length === 0 ? 1 : 0
        anchors.fill: parent

        Behavior on opacity {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 5

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                iconSize: 48
                color: Appearance.m3colors.m3outline
                text: root.emptyPlaceholderIcon
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.m3colors.m3outline
                horizontalAlignment: Text.AlignHCenter
                text: root.emptyPlaceholderText
            }
        }
    }
}
