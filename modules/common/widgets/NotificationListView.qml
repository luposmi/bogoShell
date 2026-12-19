pragma ComponentBehavior: Bound

import qs.modules.common.widgets
import qs.services
import QtQuick
import Quickshell

StyledListView { // Scrollable window
    id: root
    property bool popup: false
    property bool selectionActive: false
    property int selectedIndex: 0
    signal itemInteracted(int index)
    animateRemove: !Notifications.suppressRemoveAnimation

    spacing: root.popup ? 4 : 2

    function clampSelection() {
        const len = root.popup ? Notifications.popupAppNameList.length : Notifications.appNameList.length;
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
        if (root.count > 0)
            root.positionViewAtBeginning();
    }

    function moveSelection(delta) {
        const len = Notifications.appNameList.length;
        if (len <= 0)
            return false;
        const group = root.itemAtIndex(root.selectedIndex);
        if (group?.moveNotificationSelection(delta))
            return true;
        root.selectedIndex = Math.max(0, Math.min(len - 1, root.selectedIndex + delta));
        root.positionViewAtIndex(root.selectedIndex, ListView.Contain);
        return true;
    }

    function toggleSelectedExpanded() {
        const len = Notifications.appNameList.length;
        if (len <= 0 || root.selectedIndex < 0 || root.selectedIndex >= len)
            return false;
        root.positionViewAtIndex(root.selectedIndex, ListView.Contain);
        const item = root.itemAtIndex(root.selectedIndex);
        if (item && typeof item.toggleExpanded === "function") {
            item.toggleExpanded();
            return true;
        }
        return false;
    }

    function deleteSelected() {
        const len = Notifications.appNameList.length;
        if (len <= 0 || root.selectedIndex < 0 || root.selectedIndex >= len)
            return false;
        const appName = Notifications.appNameList[root.selectedIndex];
        const group = Notifications.groupsByAppName[appName];
        if (!group || !group.notifications || group.notifications.length === 0)
            return false;
        const item = root.itemAtIndex(root.selectedIndex);
        if (item?.deleteSelectedNotification())
            return true;
        const ids = group.notifications.map(n => n.notificationId);
        Notifications.discardNotificationsImmediately(ids);
        root.clampSelection();
        return true;
    }

    onCountChanged: root.clampSelection()

    model: ScriptModel {
        values: root.popup ? Notifications.popupAppNameList : Notifications.appNameList
    }
    delegate: NotificationGroup {
        required property int index
        required property var modelData
        popup: root.popup
        selected: !root.popup && root.selectionActive && index === root.selectedIndex
        width: ListView.view ? ListView.view.width : 0 // https://doc.qt.io/qt-6/qml-qtquick-listview.html
        notificationGroup: popup ?
            Notifications.popupGroupsByAppName[modelData] :
            Notifications.groupsByAppName[modelData]
        onPointerSelected: {
            if (!root.popup) {
                root.selectedIndex = index;
                root.itemInteracted(index);
            }
        }
        onNotificationSelected: item => {
            if (root.popup || !root.selectionActive || index !== root.selectedIndex)
                return;
            const top = item.mapToItem(root.contentItem, 0, 0).y;
            const bottom = top + Math.min(item.height, root.height);
            if (top < root.contentY)
                root.contentY = top;
            else if (bottom > root.contentY + root.height)
                root.contentY = bottom - root.height;
        }
    }
}
