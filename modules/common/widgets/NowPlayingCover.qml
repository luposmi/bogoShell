import QtQuick
import Quickshell.Widgets
import qs.modules.common
import qs.services

ClippingRectangle {
    id: root
    required property int size
    implicitWidth: size
    implicitHeight: size
    radius: Appearance.rounding.verysmall
    color: Appearance.colors.colMenuButton

    MaterialSymbol {
        anchors.centerIn: parent
        visible: art.status !== Image.Ready
        text: "music_note"
        iconSize: root.size / 2
        color: NowPlaying.ink
    }
    StyledImage {
        id: art
        anchors.fill: parent
        source: NowPlaying.artwork
        sourceSize: Qt.size(0, Math.ceil(root.size * Screen.devicePixelRatio))
        fillMode: Image.PreserveAspectCrop
    }
}
