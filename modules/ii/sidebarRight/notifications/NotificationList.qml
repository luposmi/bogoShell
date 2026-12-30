import qs.modules.common
import qs.modules.common.widgets
import qs.services
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    property bool showShortcutHints: false
    property bool selectionActive: false
    signal focusRequested()
    readonly property bool empty: Notifications.list.length === 0
    // What it needs to show everything; one line without notifications
    readonly property real neededHeight: statusRow.implicitHeight + (root.empty ? 0 : listview.contentHeight + 5)

    function resetSelection() {
        listview.resetSelection();
    }

    function moveSelection(delta) {
        return listview.moveSelection(delta);
    }

    function toggleSelectedExpanded() {
        return listview.toggleSelectedExpanded();
    }

    function deleteSelected() {
        return listview.deleteSelected();
    }

    NotificationListView { // Scrollable window
        id: listview
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: statusRow.top
        anchors.bottomMargin: 5

        clip: true
        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: listview.width
                height: listview.height
                radius: Appearance.rounding.verysmall
            }
        }

        popup: false
        selectionActive: root.selectionActive
        onItemInteracted: root.focusRequested()
    }

    // Placeholder when list is empty
    PagePlaceholder {
        shown: root.empty && root.height > 140
        icon: "notifications_active"
        description: Translation.tr("Nothing")
        shape: MaterialShape.Shape.Ghostish
        descriptionHorizontalAlignment: Text.AlignHCenter
    }

    StyledText {
        anchors {
            left: parent.left
            leftMargin: 8
            verticalCenter: statusRow.verticalCenter
        }
        visible: root.empty && root.height <= 140
        text: Translation.tr("No notifications")
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colOnLayer1
        opacity: 0.7
    }

    ButtonGroup {
        id: statusRow
        anchors {
            right: parent.right
            bottom: parent.bottom
        }
        spacing: 4

        NotificationStatusButton {
            Layout.fillWidth: false
            buttonIcon: "notifications_paused"
            shortcutKey: "n"
            showShortcutHints: root.showShortcutHints
            toggled: Notifications.silent
            onClicked: () => {
                Notifications.silent = !Notifications.silent;
            }
        }
        NotificationStatusButton {
            Layout.fillWidth: false
            buttonIcon: "delete_sweep"
            shortcutKey: "d"
            showShortcutHints: root.showShortcutHints
            onClicked: () => {
                Notifications.discardAllNotifications()
            }
        }
    }
}
