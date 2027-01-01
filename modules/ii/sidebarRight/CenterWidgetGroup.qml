import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.ii.sidebarRight.notifications
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

Rectangle {
    id: root
    property bool showShortcutHints: false
    property bool focused: false
    property bool timerTabVisible: false
    signal focusRequested()
    signal openTimerRequested()
    signal openMusicRequested()
    signal openTrainRequested()

    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection

    readonly property real neededHeight: notificationList.neededHeight + notificationList.anchors.margins * 2

    function resetSelection() {
        notificationList.resetSelection();
    }

    function handleMusicKey(key) {
        return notificationList.handleMusicKey(key);
    }

    function moveSelection(delta) {
        return notificationList.moveSelection(delta);
    }

    function toggleSelectedExpanded() {
        return notificationList.toggleSelectedExpanded();
    }

    function deleteSelected() {
        return notificationList.deleteSelected();
    }

    SectionTint { // While the keys go here, as in the bottom section
        shown: root.focused && !MenuFocus.withoutKeyboard(root.QsWindow.window)
        radius: root.radius
    }

    NotificationList {
        id: notificationList
        anchors.fill: parent
        anchors.margins: 5
        showShortcutHints: root.showShortcutHints
        selectionActive: root.focused
        timerTabVisible: root.timerTabVisible
        onFocusRequested: root.focusRequested()
        onOpenTimerRequested: root.openTimerRequested()
        onOpenMusicRequested: root.openMusicRequested()
        onOpenTrainRequested: root.openTrainRequested()
    }

    // Pass-through press detector so clicking anywhere in the notifications area
    // returns keyboard focus from the bottom panel without blocking child controls.
    MouseArea {
        anchors.fill: parent
        z: 100
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: mouse => {
            root.focusRequested();
            mouse.accepted = false;
        }
    }
}
