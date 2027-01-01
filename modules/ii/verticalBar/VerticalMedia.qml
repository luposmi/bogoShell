import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar as Bar

MouseArea {
    id: root
    visible: NowPlaying.available
    Layout.fillHeight: false
    implicitHeight: ring.implicitHeight
    implicitWidth: Appearance.sizes.verticalBarWidth
    acceptedButtons: Qt.BackButton | Qt.ForwardButton | Qt.RightButton | Qt.LeftButton
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    cursorShape: Qt.PointingHandCursor

    function openPlayer() {
        GlobalStates.musicPlayerScreen = root.QsWindow.window?.screen ?? null;
        GlobalStates.musicPlayerOpen = true;
    }
    function togglePlayer() {
        if (GlobalStates.musicPlayerOpen) {
            GlobalStates.musicPlayerOpen = false;
            return;
        }
        root.openPlayer();
    }
    onPressed: event => {
        if (event.button === Qt.RightButton)
            root.togglePlayer();
        else
            NowPlaying.transport(event.button === Qt.LeftButton ? "toggle" : event.button === Qt.BackButton ? "previous" : "next");
    }

    BarRing {
        id: ring
        objectName: "mediaRing"
        anchors.centerIn: parent
        value: NowPlaying.progress
        colArc: NowPlaying.ink
        icon: NowPlaying.playing ? "pause" : "play_arrow"
        colIcon: NowPlaying.playing ? Appearance.colors.colOnSurface : Appearance.colors.colSubtext
    }

    // Bridge the shadow gap between two layer surfaces.
    Timer { id: grace; interval: 270 }
    readonly property bool hovering: containsMouse || card.hovered
    onHoveringChanged: {
        if (hovering)
            grace.stop();
        else
            grace.restart();
    }
    Bar.StyledPopup {
        hoverTarget: root
        active: root.visible && !GlobalStates.mediaControlsOpen && !GlobalStates.musicPlayerOpen
            && (root.hovering || grace.running)
        NowPlayingCard {
            id: card
            objectName: "mediaHoverCard"
            anchors.centerIn: parent
            onOpenRequested: root.openPlayer()
        }
    }
}
