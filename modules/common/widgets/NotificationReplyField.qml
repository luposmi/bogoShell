import qs.modules.common
import qs.services
import QtQuick
import QtQuick.Controls

/**
 * Answers a notification in place: Enter or the button sends, Esc leaves the field.
 */
TextField {
    id: root
    property var notificationObject
    readonly property bool canSend: root.text.trim().length > 0

    function send() {
        if (Notifications.sendInlineReply(root.notificationObject.notificationId, root.text)) {
            root.text = "";
            root.focus = false;
        }
    }
    function release() {
        if (Notifications.replyingNotificationId === root.notificationObject?.notificationId)
            Notifications.replyingNotificationId = -1;
    }

    implicitHeight: 32
    leftPadding: 10
    rightPadding: sendButton.width + 6
    topPadding: 6
    bottomPadding: 6
    placeholderText: root.notificationObject?.inlineReplyPlaceholder || Translation.tr("Reply...")
    placeholderTextColor: Appearance.colors.colSubtext
    color: Appearance.colors.colOnLayer0
    selectedTextColor: Appearance.colors.colOnSecondaryContainer
    selectionColor: Appearance.colors.colSecondaryContainer
    renderType: Text.NativeRendering
    clip: true
    font {
        family: Appearance.font.family.main
        pixelSize: Appearance.font.pixelSize.smallie
        hintingPreference: Font.PreferFullHinting
        variableAxes: Appearance.font.variableAxes.main
    }
    background: Rectangle {
        color: Appearance.colors.colMenuButton
        radius: Appearance.rounding.verysmall
        border.width: root.activeFocus ? 1.5 : 0
        border.color: Appearance.colors.colPrimary
    }
    onActiveFocusChanged: {
        if (root.activeFocus)
            Notifications.replyingNotificationId = root.notificationObject.notificationId;
        else
            root.release();
    }
    onAccepted: root.send()
    Keys.onEscapePressed: event => {
        root.focus = false;
        event.accepted = true;
    }
    Component.onDestruction: root.release()

    RippleButton {
        id: sendButton
        anchors { right: parent.right; rightMargin: 3; verticalCenter: parent.verticalCenter }
        implicitWidth: 28
        implicitHeight: 26
        buttonRadius: Appearance.rounding.verysmall
        enabled: root.canSend
        onClicked: root.send()
        contentItem: MaterialSymbol {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: "send"
            iconSize: 17
            color: root.canSend ? Appearance.colors.colPrimary : Appearance.colors.colSubtextDim
        }
    }
}
