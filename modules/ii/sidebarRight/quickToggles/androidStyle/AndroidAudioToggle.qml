import qs
import qs.modules.common
import qs.modules.common.models.quickToggles
import qs.modules.common.widgets
import qs.services
import QtQuick
import Quickshell

AndroidQuickToggleButton {
    id: root

    toggleModel: AudioToggle {}
    useIconFillProgress: true
    iconFillValue: Audio.muted ? 0 : Math.max(0, Math.min(1, Audio.value))

    MouseArea {
        anchors.fill: parent
        z: 10
        enabled: !root.editMode
        acceptedButtons: Qt.NoButton
        onWheel: (event) => {
            Audio.adjustVolumeFromWheel(event);
            event.accepted = true;
        }
    }
}
