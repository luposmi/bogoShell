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

    implicitHeight: ring.implicitHeight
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
        Audio.adjustVolumeFromWheel(event);
        event.accepted = true;
    }

    BarRing {
        id: ring
        anchors.centerIn: parent
        value: Audio.muted ? 0 : Audio.value
        icon: {
            if (Audio.muted)
                return "volume_off";
            if (root.volumePercent <= 0)
                return "volume_mute";
            if (root.volumePercent < 50)
                return "volume_down";
            return "volume_up";
        }
        colArc: Appearance.colors.colPrimary
        colTrack: Audio.muted ? Appearance.colors.colError : Appearance.m3colors.m3surfaceContainerHighest
        colIcon: Audio.muted ? Appearance.colors.colError
            : root.volumePercent > 0 ? Appearance.colors.colOnSurface : Appearance.colors.colOutline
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
