import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.ii.bar as Bar

MouseArea {
    id: root
    property bool borderless: Config.options.bar.borderless
    property var brightnessMonitor: Brightness.getMonitorForScreen(root.QsWindow?.window?.screen)
    readonly property real brightnessValue: Math.max(0, Math.min(1, brightnessMonitor?.brightness ?? 0))
    readonly property int brightnessPercent: Math.round(brightnessValue * 100)

    implicitHeight: brightnessProgress.implicitHeight
    implicitWidth: Appearance.sizes.verticalBarWidth
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    acceptedButtons: Qt.NoButton

    onWheel: event => {
        scrolledTimer.restart();
        Brightness.adjustBrightnessFromWheel(event, root.brightnessMonitor?.screen ?? root.QsWindow?.window?.screen ?? null);
        event.accepted = true;
    }

    BarRing {
        id: brightnessProgress
        anchors.centerIn: parent
        value: root.brightnessValue
        icon: root.brightnessPercent < 35 ? "brightness_low" : root.brightnessPercent < 70 ? "brightness_medium" : "brightness_high"
        colIcon: root.brightnessPercent > 0 || number !== "" ? Appearance.colors.colOnSurface : Appearance.colors.colOutline
        // The value while pointing at it, and shortly after scrolling (the pointer may have left already)
        number: root.containsMouse || scrolledTimer.running ? String(root.brightnessPercent) : ""
    }
    Timer {
        id: scrolledTimer
        interval: 1500
    }

    Bar.StyledPopup {
        hoverTarget: root

        Column {
            anchors.centerIn: parent
            spacing: 4

            Bar.StyledPopupHeaderRow {
                icon: "brightness_high"
                label: Translation.tr("Brightness")
            }

            StyledText {
                color: Appearance.colors.colOnSurfaceVariant
                text: `${root.brightnessPercent}%`
            }
        }
    }
}
