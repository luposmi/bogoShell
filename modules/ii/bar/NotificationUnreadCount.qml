import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.verticalBar

BarStatusIcon {
    id: root
    readonly property bool showUnreadCount: Config.options.bar.indicators.notifications.showUnreadCount
    icon: Notifications.silent ? "notifications_paused" : "notifications"

    Rectangle {
        id: notifPing
        visible: !Notifications.silent && Notifications.unread > 0
        anchors {
            right: parent.right
            top: parent.top
            rightMargin: root.showUnreadCount ? 1 : 5
            topMargin: root.showUnreadCount ? -3 : -1
        }
        radius: Appearance.rounding.full
        color: Appearance.colors.colPrimary
        border.width: 1 // Sets it off from the bell
        border.color: Appearance.m3colors.m3surfaceContainerLow
        z: 1

        implicitHeight: root.showUnreadCount ? Math.max(notificationCounterText.implicitWidth, notificationCounterText.implicitHeight) : 8
        implicitWidth: implicitHeight

        StyledText {
            id: notificationCounterText
            visible: root.showUnreadCount
            anchors.centerIn: parent
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colOnPrimary
            text: Notifications.unread
        }
    }
}
