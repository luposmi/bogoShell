import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import qs.modules.ii.bar as Bar

MouseArea {
    id: root
    property bool borderless: Config.options.bar.borderless
    readonly property int volumePercent: Math.round(Audio.value * 100)

    implicitHeight: column.implicitHeight
    implicitWidth: Appearance.sizes.verticalBarWidth
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    acceptedButtons: Qt.LeftButton

    onPressed: event => {
        if (event.button === Qt.LeftButton) {
            Audio.toggleMute();
            event.accepted = true;
        }
    }

    onWheel: event => {
        if (event.angleDelta.y > 0) {
            Audio.incrementVolume();
        } else if (event.angleDelta.y < 0) {
            Audio.decrementVolume();
        }
        event.accepted = true;
    }

    Column {
        id: column
        anchors.centerIn: parent
        spacing: 2

        ClippedFilledCircularProgress {
            id: volumeProgress
            anchors.horizontalCenter: parent.horizontalCenter
            implicitSize: 20
            lineWidth: Appearance.rounding.unsharpen
            value: Audio.muted ? 0 : Math.min(1, Audio.value)
            colPrimary: Audio.muted ? Appearance.colors.colError : Appearance.colors.colOnSecondaryContainer
            enableAnimation: false
            accountForLightBleeding: !Audio.muted

            Item {
                anchors.centerIn: parent
                width: volumeProgress.implicitSize
                height: volumeProgress.implicitSize

                MaterialSymbol {
                    anchors.centerIn: parent
                    fill: 1
                    text: {
                        if (Audio.muted)
                            return "volume_off";
                        if (root.volumePercent <= 0)
                            return "volume_mute";
                        if (root.volumePercent < 50)
                            return "volume_down";
                        return "volume_up";
                    }
                    iconSize: 13
                    color: Audio.muted ? Appearance.colors.colError : Appearance.colors.colOnSecondaryContainer
                }
            }
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Audio.muted ? Appearance.colors.colError : Appearance.colors.colOnLayer1
            text: Audio.muted ? "M" : `${root.volumePercent}%`
        }
    }

    Bar.StyledPopup {
        hoverTarget: root

        Column {
            anchors.centerIn: parent
            spacing: 4

            Bar.StyledPopupHeaderRow {
                icon: Audio.muted ? "volume_off" : "volume_up"
                label: Translation.tr("Volume")
            }

            StyledText {
                color: Appearance.colors.colOnSurfaceVariant
                text: Audio.muted ? Translation.tr("Muted (%1%)").arg(root.volumePercent) : `${root.volumePercent}%`
            }
        }
    }
}
