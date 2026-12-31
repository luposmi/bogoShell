pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications

/**
 * An app's messages in the sidebar: its name, and below it the latest one in a line, or expanded all of
 * them. The same message several times is one entry with all its times, and goes away as a whole.
 */
SwipeToDismiss {
    id: root
    property var notificationGroup
    property bool expanded: false
    property bool selected: false
    property int selectedId: -1 // The entry under the cursor while expanded, by its latest message
    readonly property var notifications: root.notificationGroup?.notifications ?? []
    readonly property var entries: root.collectEntries(root.notifications)
    readonly property bool critical: root.notifications.some(n => n.urgency === NotificationUrgency.Critical.toString())
    readonly property color accent: root.critical ? Appearance.colors.colError : Appearance.colors.colPrimary
    signal entrySelected(var item)

    // The latest first. With buttons or a reply of its own, a message is not the same as another
    function collectEntries(notifications) {
        const byText = new Map();
        notifications.slice().reverse().forEach(n => {
            const key = n.actions.length > 0 || n.hasInlineReply ? n.notificationId : JSON.stringify([n.summary, n.body, n.urgency]);
            if (byText.has(key))
                byText.get(key).push(n);
            else
                byText.set(key, [n]);
        });
        return [...byText.values()];
    }
    function indexOfSelected() {
        return root.entries.findIndex(copies => copies.some(n => n.notificationId === root.selectedId));
    }
    function select(index) {
        root.selectedId = root.entries[index]?.[0].notificationId ?? -1;
        root.revealSelected();
    }
    function revealSelected() {
        Qt.callLater(() => {
            const item = root.expanded ? repeater.itemAt(root.indexOfSelected()) : null;
            if (item)
                root.entrySelected(item);
        });
    }
    function toggleExpanded() {
        root.expanded = !root.expanded;
        root.select(root.expanded ? 0 : -1);
    }
    // Whether the cursor could move within the group
    function moveSelection(delta) {
        const index = root.indexOfSelected() + delta;
        if (!root.expanded || index < 0 || index >= root.entries.length)
            return false;
        root.select(index);
        return true;
    }
    function enter(delta) {
        if (root.expanded)
            root.select(delta > 0 ? 0 : root.entries.length - 1);
    }
    function discard(notifications, atOnce) {
        const ids = notifications.map(n => n.notificationId);
        if (atOnce)
            Notifications.discardNotificationsImmediately(ids);
        else
            ids.forEach(id => Notifications.discardNotification(id));
    }
    function deleteSelected() {
        const index = root.expanded ? root.indexOfSelected() : -1;
        const copies = root.entries[index] ?? root.notifications;
        root.selectedId = (root.entries[index + 1] ?? root.entries[index - 1])?.[0].notificationId ?? -1;
        root.discard(copies, true);
        root.revealSelected();
    }

    onEntriesChanged: {
        if (root.expanded && root.indexOfSelected() < 0)
            root.select(0);
    }

    swipeable: !root.expanded
    implicitHeight: 28 + entriesView.height
    clip: heightAnimation.running
    Behavior on implicitHeight {
        enabled: !Notifications.suppressRemoveAnimation
        NumberAnimation {
            id: heightAnimation
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
    onRightClicked: root.toggleExpanded()
    onDismissed: atOnce => root.discard(root.notifications, atOnce)

    SelectionHighlight { visible: root.selected && !root.expanded }

    RowLayout {
        anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 6 }
        height: 28
        spacing: 7

        Loader {
            Layout.preferredWidth: 18
            Layout.preferredHeight: 18
            readonly property string icon: root.notificationGroup?.appIcon ?? ""
            readonly property bool isCalendar: icon === "x-office-calendar"
            sourceComponent: icon && !isCalendar ? appIcon : symbol
            Component {
                id: appIcon
                IconImage {
                    asynchronous: true
                    source: Quickshell.iconPath(root.notificationGroup?.appIcon ?? "", "image-missing")
                }
            }
            Component {
                id: symbol
                MaterialSymbol {
                    readonly property string guess: NotificationUtils.findSuitableMaterialSymbol(root.entries[0]?.[0].summary ?? "")
                    text: root.notificationGroup?.appIcon ? "calendar_month"
                        : root.critical && guess === NotificationUtils.findSuitableMaterialSymbol("") ? "warning" : guess
                    iconSize: 18
                    color: root.accent
                }
            }
        }
        StyledText {
            Layout.maximumWidth: 260
            text: root.notificationGroup?.appName || Translation.tr("Other")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smallie
            font.weight: Font.Bold
            color: root.accent
        }
        StyledText {
            Layout.fillWidth: true
            text: root.notifications.length > 1 ? root.notifications.length : ""
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
        RippleButton {
            implicitWidth: 28
            implicitHeight: 24
            buttonRadius: Appearance.rounding.verysmall
            colBackgroundHover: Appearance.colors.colMenuButtonHover
            colRipple: Appearance.colors.colMenuButtonActive
            downAction: () => {
                root.touched();
                root.toggleExpanded();
            }
            contentItem: MaterialSymbol {
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: "keyboard_arrow_down"
                iconSize: 18
                color: Appearance.colors.colSubtext
                rotation: root.expanded ? 180 : 0
                Behavior on rotation {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
        }
    }

    Column {
        id: entriesView
        property int dragIndex: -1
        property real dragDistance: 0
        function resetDrag() {
            entriesView.dragIndex = -1;
            entriesView.dragDistance = 0;
        }
        y: 28
        width: parent.width
        spacing: 2
        Repeater {
            id: repeater
            model: ScriptModel {
                values: (root.expanded ? root.entries : root.entries.slice(0, 1)).map(copies => copies[0])
            }
            delegate: NotificationTimeItem {
                id: entry
                required property int index
                required property var modelData
                list: entriesView
                position: index
                width: entriesView.width
                notificationObject: modelData
                copies: root.entries.find(copies => copies[0] === modelData) ?? [modelData]
                expanded: root.expanded
                selected: root.selected && root.expanded && modelData.notificationId === root.entries[root.indexOfSelected()]?.[0].notificationId
                onYChanged: if (selected) root.revealSelected()
                onHeightChanged: if (selected) root.revealSelected()
                onTouched: {
                    root.touched();
                    root.select(index);
                }
                onRightClicked: root.toggleExpanded()
                onDismissed: atOnce => root.discard(entry.copies, atOnce)
            }
        }
    }
}
