pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

/**
 * Provides extra features not in Quickshell.Services.Notifications:
 *  - Persistent storage
 *  - Popup notifications, with timeout
 *  - Notification groups by app
 */
Singleton {
	id: root
    component Notif: QtObject {
        id: wrapper
        required property int notificationId // Could just be `id` but it conflicts with the default prop in QtObject
        property Notification notification
        property list<var> actions: notification?.actions.filter((action) => action.identifier !== "inline-reply").map((action) => ({
            "identifier": action.identifier,
            "text": action.text,
        })) ?? []
        property bool hasInlineReply: notification?.hasInlineReply ?? false
        property string inlineReplyPlaceholder: notification?.inlineReplyPlaceholder || notification?.actions.find((action) => action.identifier === "inline-reply")?.text || ""
        property bool popup: false
        property bool unread: false
        property bool isTransient: notification?.hints.transient ?? false
        property string appIcon: notification?.appIcon ?? ""
        property string appName: notification?.appName ?? ""
        property string body: notification?.body ?? ""
        property string image: notification?.image ?? ""
        property string summary: notification?.summary ?? ""
        // What it is grouped by. notify-send is only the command a script sent it with
        readonly property string sender: ["", "notify-send"].includes(appName) ? summary || appName : appName
        property double time
        property string urgency: notification?.urgency.toString() ?? "normal"
        property Timer timer
        property bool discarded: false

        function prepareForRemoval() {
            // Dismissing a tracked notification also clears its object later.
            discarded = true;
            if (timer) {
                timer.stop();
                timer.destroy();
            }
        }

        onNotificationChanged: {
            if (notification === null && !discarded) {
                root.discardNotification(notificationId);
            }
        }
    }

    function notifToJSON(notif) {
        return {
            "notificationId": notif.notificationId,
            "actions": notif.actions,
            "appIcon": notif.appIcon,
            "appName": notif.appName,
            "body": notif.body,
            "image": notif.image,
            "summary": notif.summary,
            "time": notif.time,
            "urgency": notif.urgency,
        }
    }
    function notifToString(notif) {
        return JSON.stringify(notifToJSON(notif), null, 2);
    }

    component NotifTimer: Timer {
        required property int notificationId
        interval: 7000
        running: true
        onTriggered: () => {
            const index = root.list.findIndex((notif) => notif.notificationId === notificationId);
            const notifObject = root.list[index];
            destroy();
            if (!notifObject) return;
            notifObject.timer = null;
            if (notifObject.isTransient) root.discardNotification(notificationId);
            else root.timeoutNotification(notificationId);
        }
    }

    property bool silent: false
    property int unread: 0
    property var filePath: Directories.notificationsPath
    property list<Notif> list: []
    property var popupList: list.filter((notif) => notif.popup);
    property int replyingNotificationId: -1
    property bool suppressRemoveAnimation: false
    readonly property bool hasPopupInlineReply: popupList.some((notif) => notif.hasInlineReply)

    Timer {
        id: suppressRemoveAnimTimer
        interval: 50
        onTriggered: root.suppressRemoveAnimation = false
    }
    property bool popupInhibited: (GlobalStates?.sidebarRightOpen ?? false) || silent
    property var latestTimeForApp: ({})
    Component {
        id: notifComponent
        Notif {}
    }
    Component {
        id: notifTimerComponent
        NotifTimer {}
    }

    function stringifyList(list) {
        return JSON.stringify(list.map((notif) => notifToJSON(notif)), null, 2);
    }
    
    onListChanged: {
        // Update latest time for each app
        root.list.forEach((notif) => {
            if (!root.latestTimeForApp[notif.sender] || notif.time > root.latestTimeForApp[notif.sender]) {
                root.latestTimeForApp[notif.sender] = Math.max(root.latestTimeForApp[notif.sender] || 0, notif.time);
            }
        });
        // Remove apps that no longer have notifications
        Object.keys(root.latestTimeForApp).forEach((appName) => {
            if (!root.list.some((notif) => notif.sender === appName)) {
                delete root.latestTimeForApp[appName];
            }
        });
    }

    function appNameListForGroups(groups) {
        return Object.keys(groups).sort((a, b) => {
            // Sort by time, descending
            return groups[b].time - groups[a].time;
        });
    }

    function groupsForList(list) {
        const groups = {};
        list.forEach((notif) => {
            if (!groups[notif.sender]) {
                groups[notif.sender] = {
                    appName: notif.sender,
                    appIcon: notif.appIcon,
                    notifications: [],
                    time: 0
                };
            }
            groups[notif.sender].notifications.push(notif);
            // Always set to the latest time in the group
            groups[notif.sender].time = latestTimeForApp[notif.sender] || notif.time;
        });
        return groups;
    }

    property var groupsByAppName: groupsForList(root.list)
    property var popupGroupsByAppName: groupsForList(root.popupList)
    property list<string> appNameList: appNameListForGroups(root.groupsByAppName)
    property list<string> popupAppNameList: appNameListForGroups(root.popupGroupsByAppName)

    // Quickshell's notification IDs starts at 1 on each run, while saved notifications
    // can already contain higher IDs. This is for avoiding id collisions
    property int idOffset
    signal initDone();
    signal notify(notification: var);
    signal discard(id: int);
    signal discardAll();
    signal timeout(id: var);

	NotificationServer {
        id: notifServer
        // actionIconsSupported: true
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        bodySupported: true
        imageSupported: true
        inlineReplySupported: true
        keepOnReload: false
        persistenceSupported: true

        onNotification: (notification) => {
            notification.tracked = true
            const newNotifObject = notifComponent.createObject(root, {
                "notificationId": notification.id + root.idOffset,
                "notification": notification,
                "time": Date.now(),
            });
			root.list = [...root.list, newNotifObject];

            // Popup
            if (!root.popupInhibited) {
                newNotifObject.popup = true;
                if (notification.expireTimeout != 0) {
                    newNotifObject.timer = notifTimerComponent.createObject(root, {
                        "notificationId": newNotifObject.notificationId,
                        "interval": notification.expireTimeout < 0 ? (Config?.options.notifications.timeout ?? 7000) : notification.expireTimeout,
                    });
                }
                newNotifObject.unread = true;
                root.unread++;
            }
            root.notify(newNotifObject);
            // console.log(notifToString(newNotifObject));
            notifFileView.setText(stringifyList(root.list));
        }
    }

    function markAllRead() {
        root.list.forEach((notif) => {
            notif.unread = false;
        });
        root.unread = 0;
    }

    function discardNotification(id) {
        root.discardNotifications([id]);
    }

    function discardNotifications(ids) {
        const selected = new Set(ids);
        let removedUnread = 0;
        const remaining = root.list.filter(notif => {
            if (!selected.has(notif.notificationId))
                return true;
            notif.prepareForRemoval();
            if (notif.unread)
                removedUnread++;
            return false;
        });
        if (remaining.length !== root.list.length) {
            root.unread = Math.max(0, root.unread - removedUnread);
            if (selected.has(root.replyingNotificationId))
                root.replyingNotificationId = -1;
            root.list = remaining;
            notifFileView.setText(stringifyList(remaining));
        }
        // Snapshot before dismissing, since dismiss() changes the tracked list.
        const tracked = notifServer.trackedNotifications.values.filter(notif => selected.has(notif.id + root.idOffset));
        tracked.forEach(notif => notif.dismiss());
        selected.forEach(id => root.discard(id));
    }

    function discardNotificationsImmediately(ids) {
        root.suppressRemoveAnimation = true;
        suppressRemoveAnimTimer.restart();
        root.discardNotifications(ids);
    }

    function discardAllNotifications() {
        root.list.forEach(notif => notif.prepareForRemoval());
        root.list = []
        root.unread = 0
        root.replyingNotificationId = -1
        notifFileView.setText(stringifyList(root.list));
        notifServer.trackedNotifications.values.slice().forEach((notif) => {
            notif.dismiss()
        })
        root.discardAll();
    }

    function sendInlineReply(id, replyText) {
        const trimmed = (replyText ?? "").replace(/^\s+|\s+$/g, "");
        if (trimmed.length === 0) return false;
        const notifServerIndex = notifServer.trackedNotifications.values.findIndex((notif) => notif.id + root.idOffset === id);
        if (notifServerIndex !== -1) {
            const notifServerNotif = notifServer.trackedNotifications.values[notifServerIndex];
            if (notifServerNotif.hasInlineReply) {
                console.log("[Notifications] Sending inline reply for ID: " + id);
                if (root.replyingNotificationId === id) {
                    root.replyingNotificationId = -1;
                }
                notifServerNotif.sendInlineReply(replyText);
                root.discardNotification(id);
                return true;
            }
        } else {
            console.log("[Notifications] Notification not found in server for inline reply: " + id);
        }
        return false;
    }

    function cancelTimeout(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (root.list[index] != null)
            root.list[index].timer?.stop();
    }

    function timeoutNotification(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (root.list[index] != null)
            root.list[index].popup = false;
        root.timeout(id);
    }

    function timeoutAll() {
        root.popupList.forEach((notif) => {
            root.timeout(notif.notificationId);
        })
        root.popupList.forEach((notif) => {
            notif.popup = false;
        });
    }

    function attemptInvokeAction(id, notifIdentifier) {
        console.log("[Notifications] Attempting to invoke action with identifier: " + notifIdentifier + " for notification ID: " + id);
        const notifServerIndex = notifServer.trackedNotifications.values.findIndex((notif) => notif.id + root.idOffset === id);
        console.log("Notification server index: " + notifServerIndex);
        if (notifServerIndex !== -1) {
            const notifServerNotif = notifServer.trackedNotifications.values[notifServerIndex];
            const action = notifServerNotif.actions.find((action) => action.identifier === notifIdentifier);
            // console.log("Action found: " + JSON.stringify(action));
            action.invoke()
        } 
        else {
            console.log("Notification not found in server: " + id)
        }
        root.discardNotification(id);
    }

    function refresh() {
        notifFileView.reload()
    }

    Component.onCompleted: {
        refresh()
    }

    FileView {
        id: notifFileView
        path: Qt.resolvedUrl(filePath)
        onLoaded: {
            const fileContents = notifFileView.text()
            root.list = JSON.parse(fileContents).map((notif) => {
                return notifComponent.createObject(root, {
                    "notificationId": notif.notificationId,
                    "actions": [], // Notification actions are meaningless if they're not tracked by the server or the sender is dead
                    "appIcon": notif.appIcon,
                    "appName": notif.appName,
                    "body": notif.body,
                    "image": notif.image,
                    "summary": notif.summary,
                    "time": notif.time,
                    "urgency": notif.urgency,
                });
            });
            // Find largest notificationId
            let maxId = 0
            root.list.forEach((notif) => {
                maxId = Math.max(maxId, notif.notificationId)
            })

            console.log("[Notifications] File loaded")
            root.idOffset = maxId
            root.initDone()
        }
        onLoadFailed: (error) => {
            if(error == FileViewError.FileNotFound) {
                console.log("[Notifications] File not found, creating new file.")
                root.list = []
                notifFileView.setText(stringifyList(root.list));
            } else {
                console.log("[Notifications] Error loading file: " + error)
            }
        }
    }
}
