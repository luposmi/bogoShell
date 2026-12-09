import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

QuickToggleModel {
    name: Translation.tr("Audio output")
    shortcutKey: "a"
    statusText: toggled ? `${Math.round(Audio.value * 100)}%` : Translation.tr("Muted")
    tooltipText: Translation.tr("Audio output | Scroll for volume, right-click for volume mixer & device selector")
    toggled: !Audio.muted
    icon: {
        if (Audio.muted)
            return "volume_off";
        const pct = Math.round(Audio.value * 100);
        if (pct <= 0)
            return "volume_mute";
        if (pct < 50)
            return "volume_down";
        return "volume_up";
    }
    mainAction: () => {
        Audio.toggleMute()
    }
    hasMenu: true
}
