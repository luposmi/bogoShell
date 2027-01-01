import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import Quickshell
import qs.modules.ii.bar as Bar
import qs.modules.ii.overlay.transit
import "../overlay/transit/transit.js" as TransitData

// Shows the currently pinned KVV departure in the vertical bar as a unified
// two-part badge: flush line-colored top cap joined to a dark countdown body.
MouseArea {
    id: root
    readonly property alias ticket: barTicket
    readonly property alias ticketVisible: ticketPopup.active
    readonly property var pin: Transit.pinnedDeparture
    readonly property var lineColors: TransitData.lineColor(pin?.line ?? "", pin?.mode ?? "train")
    readonly property int minutes: pin ? TransitData.minutesLeft(pin, Transit.now) : 0
    readonly property bool urgent: !!pin && TransitData.departureTime(pin) - Transit.now <= 120000
    readonly property bool hasError: !!pin && (pin.cancelled || pin.stale || (pin.delay ?? 0) > 0)
    readonly property bool showDelay: !!pin?.delay && !pin.cancelled && !pin.stale
    readonly property bool showStatusIcon: !!pin && !showDelay && (pin.cancelled || pin.stale || urgent)
    readonly property color statusAccent: !pin ? Appearance.colors.colOnLayer1
        : pin.cancelled || pin.stale ? Appearance.colors.colError
        : urgent ? Appearance.colors.colTertiary
        : (pin.delay ?? 0) > 0 ? Appearance.colors.colError
        : Appearance.colors.colOnSurface
    readonly property color frameBorder: root.hasError ? ColorUtils.transparentize(Appearance.colors.colError, 0.45)
        : root.urgent ? ColorUtils.transparentize(Appearance.colors.colTertiary, 0.35)
        : root.containsMouse ? Appearance.colors.colOutline
        : Appearance.colors.colOutlineVariant

    visible: !!pin
    implicitWidth: 36
    implicitHeight: badgeColumn.implicitHeight
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    cursorShape: Qt.PointingHandCursor

    onPressed: Transit.openPinnedDeparture()

    Rectangle {
        id: badgeFrame
        anchors.fill: parent
        radius: 6
        color: root.containsMouse
            ? Appearance.colors.colLayer1Hover
            : (root.urgent ? ColorUtils.transparentize(Appearance.colors.colTertiary, 0.86)
                : root.hasError ? ColorUtils.transparentize(Appearance.colors.colError, 0.90)
                : Appearance.colors.colLayer1)
        border.width: 1
        border.color: root.frameBorder

        Column {
            id: badgeColumn
            anchors.left: parent.left
            anchors.right: parent.right
            topPadding: 1
            bottomPadding: 1

            // Flush line-colored top cap joined directly to the countdown body
            Rectangle {
                width: parent.width - 2
                x: 1
                height: lineText.implicitHeight + 4
                topLeftRadius: badgeFrame.radius - 1
                topRightRadius: badgeFrame.radius - 1
                bottomLeftRadius: 0
                bottomRightRadius: 0
                color: root.lineColors.background

                StyledText {
                    id: lineText
                    anchors.centerIn: parent
                    width: Math.max(0, parent.width - 4)
                    horizontalAlignment: Text.AlignHCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 8
                    elide: Text.ElideRight
                    text: root.pin?.line ?? ""
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    color: root.lineColors.text
                }
            }

            // Countdown & optional alert/delay body
            Item {
                width: parent.width
                height: bodyColumn.implicitHeight + 8

                Column {
                    id: bodyColumn
                    anchors.centerIn: parent
                    spacing: 1

                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        objectName: "barDepartureMinutes"
                        text: root.pin?.cancelled ? "✕"
                            : !root.minutes ? Translation.tr("Now")
                            : root.minutes >= 60 ? Math.floor(root.minutes / 60) + "h+" : `${root.minutes}′`
                        font.family: Appearance.font.family.numbers
                        font.pixelSize: !root.minutes || root.minutes >= 60 ? Appearance.font.pixelSize.smallie : Appearance.font.pixelSize.small
                        font.weight: Font.Bold
                        color: root.statusAccent
                    }
                    MaterialSymbol {
                        objectName: "barDepartureStatusIcon"
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.showStatusIcon
                        text: root.pin?.cancelled ? "cancel" : root.pin?.stale ? "cloud_off" : "alarm"
                        fill: 1
                        color: root.statusAccent
                        iconSize: 14
                    }
                    StyledText {
                        objectName: "barDepartureDelay"
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.showDelay
                        text: root.showDelay ? (root.pin.delay > 0 ? "+" : "") + root.pin.delay : ""
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Bold
                        color: Appearance.colors.colError
                    }
                }
            }
        }
    }

    Bar.StyledPopup {
        id: ticketPopup
        hoverTarget: root
        active: !!root.pin && root.visible && root.containsMouse
        DepartureTicket {
            id: barTicket
            anchors.centerIn: parent
            departure: root.pin
        }
    }
}
