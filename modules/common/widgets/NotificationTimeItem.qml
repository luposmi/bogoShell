pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications

/**
 * A message in the sidebar, with its time in a column on the left. Collapsed it is a single line.
 * Pointing at it shows the buttons that copy and dismiss it.
 */
SwipeToDismiss {
    id: root
    required property var notificationObject
    property var copies: [root.notificationObject] // The same message again, the latest first
    property bool expanded: false
    property bool selected: false
    readonly property bool critical: root.notificationObject.urgency === NotificationUrgency.Critical.toString()
    readonly property string body: NotificationUtils.processNotificationBody(root.notificationObject.body, root.notificationObject.appName || root.notificationObject.summary).replace(/\n/g, "<br/>")
    readonly property bool untitled: root.body !== "" && root.notificationObject.summary === root.notificationObject.sender // Its title is the group's name
    readonly property color titleColor: root.critical ? Appearance.colors.colError : Appearance.colors.colOnLayer0
    readonly property bool hasImage: root.expanded && root.notificationObject.image !== ""
    readonly property var olderCopies: root.expanded ? root.copies.slice(1) : []
    readonly property int shownCopies: root.olderCopies.length > 5 ? 4 : root.olderCopies.length
    readonly property real margin: root.expanded ? 6 : 4

    function timeText(stamp) {
        const date = new Date(stamp);
        const midnight = new Date(DateTime.clock.date);
        midnight.setHours(0, 0, 0, 0);
        const days = Math.ceil((midnight - date) / 86400000);
        return Qt.locale().toString(date, days <= 0 ? Config.options?.time.format ?? "hh:mm" : days < 7 ? "ddd" : "d MMM");
    }

    passive: !root.expanded
    implicitHeight: Math.max(content.implicitHeight, root.hasImage ? 22 + picture.height : 0) + root.margin * 2

    SelectionHighlight { visible: root.selected }

    HoverHandler { id: hover }

    StyledText {
        id: time
        anchors { left: parent.left; leftMargin: 10; baseline: content.top; baselineOffset: (!root.untitled ? title : root.expanded ? bodyText : bodyLine).baselineOffset }
        text: root.timeText(root.notificationObject.time)
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
    }

    StyledImage {
        id: picture
        visible: root.hasImage
        anchors { left: time.left; top: content.top; topMargin: 22 }
        width: 34
        height: 34
        source: root.hasImage ? root.notificationObject.image : ""
        fillMode: Image.PreserveAspectFit
        verticalAlignment: Image.AlignTop
        cache: false
        asynchronous: true
    }

    ColumnLayout {
        id: content
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 56; rightMargin: 10; topMargin: root.margin }
        spacing: 2

        RowLayout {
            Layout.fillWidth: true
            visible: !root.untitled || !root.expanded
            Layout.rightMargin: tools.visible ? tools.width : 0
            spacing: 7
            StyledText {
                id: title
                Layout.fillWidth: root.expanded || !root.body
                Layout.maximumWidth: root.expanded || !root.body ? Number.POSITIVE_INFINITY : content.width * 0.7
                visible: text !== "" && !root.untitled
                text: root.notificationObject.summary
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: root.expanded ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.smallie
                font.weight: root.expanded ? Font.Bold : Font.Normal
                color: root.titleColor
            }
            StyledText {
                id: bodyLine
                Layout.fillWidth: true
                visible: !root.expanded && root.body !== ""
                text: root.body.replace(/<br\/?>/g, " ")
                textFormat: Text.StyledText
                elide: Text.ElideRight
                wrapMode: Text.Wrap // Without it, this text format does not elide
                maximumLineCount: 1
                font.pixelSize: Appearance.font.pixelSize.smallie
                color: root.untitled ? root.titleColor : Appearance.colors.colSubtext
                linkColor: color
            }
        }

        StyledText {
            id: bodyText
            Layout.fillWidth: true
            Layout.rightMargin: root.untitled ? tools.width : 0
            visible: root.expanded && root.body !== ""
            text: `<style>img{max-width:${content.width}px;} a{color:${Appearance.colors.colPrimary};}</style>${root.body}` // linkColor does not reach rich text
            textFormat: Text.RichText
            wrapMode: Text.Wrap
            font.pixelSize: root.untitled ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.smallie
            font.weight: root.untitled && root.body.length < 60 ? Font.Bold : Font.Normal
            color: root.untitled ? root.titleColor : Appearance.colors.colSubtext
            onLinkActivated: link => {
                Qt.openUrlExternally(link);
                GlobalStates.sidebarRightOpen = false;
            }
            PointingHandLinkHover {}
        }

        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 2
            visible: root.olderCopies.length > 0
            spacing: 18
            Repeater {
                model: root.olderCopies.slice(0, root.shownCopies).map(copy => root.timeText(copy.time))
                    .concat(root.olderCopies.length > root.shownCopies ? [`+${root.olderCopies.length - root.shownCopies}`] : [])
                delegate: StyledText {
                    required property string modelData
                    text: modelData
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtextDim
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: root.expanded && root.notificationObject.actions.length > 0
            spacing: 6
            Repeater {
                model: root.expanded ? root.notificationObject.actions : []
                delegate: RippleButton {
                    id: action
                    required property var modelData
                    required property int index
                    implicitHeight: 27
                    implicitWidth: Math.min(actionText.implicitWidth + 20, content.width)
                    buttonRadius: Appearance.rounding.verysmall
                    colBackground: Appearance.colors.colMenuButton
                    colBackgroundHover: Appearance.colors.colMenuButtonHover
                    colRipple: Appearance.colors.colMenuButtonActive
                    onClicked: Notifications.attemptInvokeAction(root.notificationObject.notificationId, action.modelData.identifier)
                    contentItem: StyledText {
                        id: actionText
                        horizontalAlignment: Text.AlignHCenter
                        text: action.modelData.text
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: action.index === 0 ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                    }
                }
            }
        }

        Loader {
            Layout.fillWidth: true
            Layout.topMargin: 4
            active: root.expanded && root.notificationObject.hasInlineReply
            visible: active
            sourceComponent: NotificationReplyField { notificationObject: root.notificationObject }
        }
    }

    component Tool: RippleButton {
        id: tool
        property string symbol
        implicitWidth: 26
        implicitHeight: 24
        buttonRadius: Appearance.rounding.verysmall
        colBackgroundHover: Appearance.colors.colMenuButtonHover
        colRipple: Appearance.colors.colMenuButtonActive
        contentItem: MaterialSymbol {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: tool.symbol
            iconSize: 17
            color: Appearance.colors.colOnLayer0
        }
    }
    Row {
        id: tools
        anchors { right: parent.right; rightMargin: 6; top: parent.top; topMargin: root.margin - 3 }
        visible: root.expanded && hover.hovered
        Tool {
            symbol: copiedTimer.running ? "check" : "content_copy"
            onClicked: {
                Quickshell.clipboardText = root.notificationObject.body || root.notificationObject.summary;
                copiedTimer.restart();
            }
            Timer { id: copiedTimer; interval: 1500 }
        }
        Tool {
            symbol: "close"
            onClicked: root.slideOut(false)
        }
    }
}
