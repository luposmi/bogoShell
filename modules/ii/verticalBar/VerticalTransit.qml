import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.ii.bar as Bar
import qs.modules.ii.overlay
import qs.modules.ii.overlay.transit
import "../overlay/transit/transit.js" as TransitData

// The next connection of the first starred route: its first line and the minutes until it leaves
// (until you have to leave, with a walking time). Click: the departures widget.
MouseArea {
    id: root
    readonly property var route: Transit.barRoute
    readonly property var result: route ? Transit.results[route.key] ?? null : null
    readonly property list<var> trips: route ? TransitData.reachable(result?.items ?? [], Transit.now, route.walk) : []
    readonly property var next: trips[0] ?? null
    readonly property real leaves: next ? next.departure - (route.walk ?? 0) * 60000 : 0
    readonly property int minutes: next ? Math.max(0, Math.floor((leaves - Transit.now) / 60000)) : 0

    visible: route !== null && next !== null
    implicitWidth: Appearance.sizes.verticalBarWidth
    implicitHeight: visible ? content.implicitHeight + 8 : 0
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    acceptedButtons: Qt.LeftButton
    cursorShape: Qt.PointingHandCursor

    onPressed: event => {
        if (!Persistent.states.overlay.open.includes("departures"))
            Persistent.states.overlay.open = [...Persistent.states.overlay.open, "departures"];
        Persistent.states.overlay.departures.tab = 0;
        OverlayContext.focusedWidget = "departures";
        GlobalStates.overlayOpen = true;
    }

    Column {
        id: content
        anchors.centerIn: parent
        spacing: 2
        LineChip {
            anchors.horizontalCenter: parent.horizontalCenter
            line: root.next?.lines[0]?.line ?? ""
            mode: root.next?.lines[0]?.mode ?? "train"
            pixelSize: Appearance.font.pixelSize.smallest
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.next?.cancelled ? "✕" : `${root.minutes}′`
            font.family: Appearance.font.family.numbers
            font.pixelSize: Appearance.font.pixelSize.small
            color: root.next?.cancelled || (root.next?.delay ?? 0) >= 3 ? Appearance.colors.colError : Appearance.colors.colOnLayer1
        }
    }

    Bar.StyledPopup {
        hoverTarget: root

        Column {
            anchors.centerIn: parent
            spacing: 4

            Bar.StyledPopupHeaderRow {
                icon: "train"
                label: root.route ? `${root.route.from.name} → ${root.route.to.name}` : ""
            }

            Repeater {
                model: root.trips.slice(0, 3)
                delegate: StyledText {
                    required property var modelData
                    color: modelData.cancelled ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
                    text: `${TransitData.clock(modelData.departurePlanned)}`
                        + (modelData.delay ? ` (${modelData.delay > 0 ? "+" : ""}${modelData.delay})` : "")
                        + `  ${modelData.lines.map(line => line.line).join(" → ")}`
                        + (modelData.platform ? `  ·  ${Translation.tr("Pl.")} ${modelData.platform}` : "")
                        + `  ·  ${Translation.tr("arr")} ${TransitData.clock(modelData.arrival)}`
                        + (modelData.cancelled ? `  ·  ${Translation.tr("cancelled")}` : "")
                }
            }

            StyledText {
                visible: (root.route?.walk ?? 0) > 0
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.smaller
                text: Translation.tr("Leave in %1 min (%2 min walk)").arg(root.minutes).arg(root.route?.walk ?? 0)
            }

            StyledText {
                visible: (root.next?.notices.length ?? 0) > 0
                color: Appearance.colors.colError
                font.pixelSize: Appearance.font.pixelSize.smaller
                text: root.next?.notices[0]?.title ?? ""
            }
        }
    }
}
