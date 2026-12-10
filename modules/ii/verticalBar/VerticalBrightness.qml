import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import qs.modules.ii.bar as Bar

MouseArea {
    id: root
    property bool borderless: Config.options.bar.borderless
    property var brightnessMonitor: Brightness.getMonitorForScreen(root.QsWindow.window?.screen)
    readonly property real brightnessValue: Math.max(0, Math.min(1, brightnessMonitor?.brightness ?? 0))
    readonly property int brightnessPercent: Math.round(brightnessValue * 100)

    implicitHeight: brightnessProgress.implicitHeight
    implicitWidth: Appearance.sizes.verticalBarWidth
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    acceptedButtons: Qt.NoButton

    onWheel: event => {
        if (event.angleDelta.y > 0) {
            Brightness.increaseBrightness();
        } else if (event.angleDelta.y < 0) {
            Brightness.decreaseBrightness();
        }
        event.accepted = true;
    }

    ClippedFilledCircularProgress {
        id: brightnessProgress
        anchors.centerIn: parent
        implicitSize: 20
        lineWidth: Appearance.rounding.unsharpen
        value: root.brightnessValue
        colPrimary: Appearance.colors.colOnSecondaryContainer
        enableAnimation: false
        accountForLightBleeding: true

        Item {
            anchors.centerIn: parent
            width: brightnessProgress.implicitSize
            height: brightnessProgress.implicitSize

            MaterialSymbol {
                anchors.centerIn: parent
                fill: 1
                text: {
                    if (root.brightnessPercent < 35)
                        return "brightness_low";
                    if (root.brightnessPercent < 70)
                        return "brightness_medium";
                    return "brightness_high";
                }
                iconSize: 13
                color: Appearance.colors.colOnSecondaryContainer
            }
        }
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
