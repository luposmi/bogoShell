import qs
import qs.modules.common
import qs.services
import QtQuick

// Left click mutes, right click opens the volume mixer
BarLevel {
    id: root

    value: Audio.value
    arcValue: Audio.muted ? 0 : root.value
    icon: {
        if (Audio.muted)
            return "volume_off";
        if (root.percent <= 0)
            return "volume_mute";
        if (root.percent < 50)
            return "volume_down";
        return "volume_up";
    }
    colArc: Appearance.colors.colPrimary
    colTrack: Audio.muted ? Appearance.colors.colError : Appearance.m3colors.m3surfaceContainerHighest
    colIcon: Audio.muted ? Appearance.colors.colError
        : root.percent > 0 || root.showsNumber ? Appearance.colors.colOnSurface : Appearance.colors.colOutline

    onPressed: event => {
        if (event.button === Qt.LeftButton)
            Audio.toggleMute();
        else
            GlobalStates.sidebarDialogRequested("showAudioOutputDialog");
    }

    onWheel: event => {
        root.showNumber();
        Audio.adjustVolumeFromWheel(event);
        event.accepted = true;
    }
}
