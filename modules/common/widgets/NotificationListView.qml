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

    spacing: root.popup ? 4 : 6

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
        root.itemAtIndex(0)?.enter?.(1);
    }

    function moveSelection(delta) {
        if (root.count === 0)
            return false;
        if (root.itemAtIndex(root.selectedIndex)?.moveSelection(delta))
            return true;
        const next = Math.max(0, Math.min(root.count - 1, root.selectedIndex + delta));
        if (next === root.selectedIndex)
            return true;
        root.selectedIndex = next;
        root.positionViewAtIndex(next, ListView.Contain);
        root.itemAtIndex(next)?.enter(delta);
        return true;
    }

    function toggleSelectedExpanded() {
        root.positionViewAtIndex(root.selectedIndex, ListView.Contain);
        const group = root.itemAtIndex(root.selectedIndex);
        group?.toggleExpanded();
        return Boolean(group);
    }

    function deleteSelected() {
        const group = root.itemAtIndex(root.selectedIndex);
        group?.deleteSelected();
        root.clampSelection();
        return Boolean(group);
    }

    onCountChanged: root.clampSelection()

    model: ScriptModel {
        values: root.popup ? Notifications.popupAppNameList : Notifications.appNameList
    }
    delegate: root.popup ? popupGroup : group

    Component {
        id: popupGroup
        NotificationGroup {
            required property int index
            required property var modelData
            width: ListView.view ? ListView.view.width : 0 // https://doc.qt.io/qt-6/qml-qtquick-listview.html
            notificationGroup: Notifications.popupGroupsByAppName[modelData]
        }
    }
    Component {
        id: group
        NotificationTimeGroup {
            required property int index
            required property var modelData
            list: root
            position: index
            selected: root.selectionActive && index === root.selectedIndex
            width: ListView.view ? ListView.view.width : 0
            notificationGroup: Notifications.groupsByAppName[modelData]
            onTouched: {
                root.selectedIndex = index;
                root.itemInteracted(index);
            }
            onEntrySelected: item => {
                if (!selected)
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
}
