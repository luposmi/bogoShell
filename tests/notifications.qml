import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Driven by test_notifications_ui.py, which saves the messages: the sidebar's list with its keys and the
// mouse (events are sent inside the window).
ShellRoot {
    id: root
    property int step: 0
    property bool busy: false // Sending events lets timers run
    property int listChanges: 0
    property var discarded: []

    Connections {
        target: Notifications
        function onListChanged() { root.listChanges++; }
        function onDiscard(id) { root.discarded.push(id); }
    }

    PanelWindow {
        id: window
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:notifications-test"
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 415
        implicitHeight: 600
        color: "black"
        NotificationListView {
            id: list
            anchors.fill: parent
            selectionActive: true
        }
    }
    TestCase { id: driver; when: false; name: "Notifications" }

    function check(actual, expected, message) {
        if (JSON.stringify(actual) === JSON.stringify(expected))
            return;
        console.error(`FAIL: ${message}: ${JSON.stringify(actual)} instead of ${JSON.stringify(expected)}`);
        Qt.quit();
        throw new Error(message);
    }
    function group() { return list.itemAtIndex(list.selectedIndex); }
    // The group and the message under the cursor
    function cursor() {
        const at = group();
        return [at.notificationGroup.appName, at.entries[at.indexOfSelected()]?.[0].summary ?? ""];
    }
    function titles(app) {
        return (Notifications.groupsByAppName[app]?.notifications ?? []).map(n => n.summary);
    }
    // An entry's middle, in the list
    function middle(app, index) {
        for (let i = 0; i < list.count; i++) {
            const item = list.itemAtIndex(i);
            if (item.notificationGroup.appName !== app)
                continue;
            const column = item.children[item.children.length - 1].children.find(child => child.dragIndex !== undefined);
            const entry = column.children.filter(child => child.copies !== undefined)[index];
            return entry.mapToItem(list, entry.width / 2, entry.height / 2);
        }
    }

    readonly property var steps: [
        () => {
            check(Notifications.appNameList, ["Mail", "Builds", "Power", "Script", "Other script"], "groups, the latest first, by title if sent with notify-send");
            check(cursor(), ["Mail", ""], "the first group is selected");
            check(group().entries.map(copies => copies.length), [1, 1, 1], "different messages stay apart");
            check(list.itemAtIndex(1).entries.map(copies => copies.length), [50, 1], "the same message is one entry");
            check(list.itemAtIndex(1).entries[0].every(n => n.time > 0), true, "with all its times");
            list.moveSelection(1);
            check(cursor(), ["Builds", ""], "down passes a collapsed group");
            list.moveSelection(-1);
            list.toggleSelectedExpanded();
            check(cursor(), ["Mail", "Third"], "expanding selects the latest message");
            list.moveSelection(1);
            check(cursor(), ["Mail", "Second"], "down goes through the messages");
            list.deleteSelected();
        },
        () => {
            check(titles("Mail"), ["First", "Third"], "dismissing takes only that message");
            check(cursor(), ["Mail", "First"], "and selects the next one");
            list.moveSelection(1);
            check(cursor(), ["Builds", ""], "down leaves the group at its end");
            list.toggleSelectedExpanded();
            list.moveSelection(-1);
            check(cursor(), ["Mail", "First"], "up enters the group above at its end");
            list.moveSelection(1);
            check(cursor(), ["Builds", "Done"], "down enters the next one at its start");
            const copies = group().entries[0];
            const ids = copies.map(n => n.notificationId);
            copies[0].unread = copies[1].unread = group().entries[1][0].unread = true;
            Notifications.unread = 3;
            Notifications.replyingNotificationId = ids[1];
            root.listChanges = 0;
            root.discarded = [];
            list.deleteSelected();
            check(root.listChanges, 1, "one history update for all copies");
            check(root.discarded, ids, "each copy signals dismissal once");
            check(Notifications.unread, 1, "only the remaining unread message counts");
            check(Notifications.replyingNotificationId, -1, "dismissal closes the active reply");
        },
        () => {
            check(titles("Builds"), ["Failed"], "a repeated message goes away as a whole");
            check(cursor(), ["Builds", "Failed"], "and the other one stays");
            list.moveSelection(1);
            check(cursor(), ["Power", ""], "to the last group");
            for (let i = 0; i < 4; i++)
                list.moveSelection(1);
            check(cursor(), ["Other script", ""], "and no further than the end");
        },
        () => {
            const at = middle("Mail", 1);
            driver.mouseClick(list, at.x, at.y);
            check(cursor(), ["Mail", "First"], "a click selects a message");
            driver.mouseClick(list, at.x, at.y, Qt.MiddleButton);
        },
        () => {},
        () => {
            check(titles("Mail"), ["Third"], "a middle click dismisses a message");
            const at = middle("Mail", 0);
            driver.mousePress(list, at.x, at.y);
            for (let x = 10; x <= 120; x += 10)
                driver.mouseMove(list, at.x + x, at.y, -1, Qt.LeftButton);
            driver.mouseRelease(list, at.x + 120, at.y);
        },
        () => {},
        () => {
            check(titles("Mail"), [], "dragging it aside does too");
            const at = middle("Power", 0);
            driver.mouseClick(list, at.x, at.y, Qt.RightButton);
            check(cursor(), ["Power", "Battery"], "a right click expands a group");
            driver.mouseClick(list, at.x, at.y, Qt.RightButton);
            check(group().expanded, false, "and collapses it");
            root.listChanges = 0;
            root.discarded = [];
            driver.mouseClick(list, at.x, at.y, Qt.MiddleButton);
        },
        () => {},
        () => {
            check(Notifications.appNameList, ["Builds", "Script", "Other script"], "a middle click on a collapsed group dismisses all of it");
            check(root.listChanges, 1, "animated group dismissal also updates history once");
            check(root.discarded.length, 2, "both animated messages signal dismissal");
            console.log("PASS: keys, repeated messages and the mouse in the sidebar's notifications");
            Qt.quit();
        }
    ]

    Component.onCompleted: Config.blockWrites = true
    Timer {
        interval: 700
        running: true
        repeat: true
        onTriggered: {
            if (root.busy)
                return;
            root.busy = true;
            root.steps[root.step++]();
            root.busy = false;
        }
    }
}
