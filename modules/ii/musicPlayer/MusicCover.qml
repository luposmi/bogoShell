import QtQuick
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The cover of a song: the one in its file, or the picture from YouTube Music.
 */
ClippingRectangle {
    id: root
    property var track: null
    property real size: 24
    property bool wanted: true // False for rows that are not shown
    property bool localFile: false // Also cache remote thumbnails locally (for ColorQuantizer)
    property string path: ""
    readonly property string id: root.track?.id ?? ""
    readonly property bool inFile: Boolean(root.track) && (root.track.source === "local" ? root.track.cover : root.track.copy)
    readonly property bool needsFetch: root.inFile || (root.localFile && Boolean(root.track?.thumb))
    readonly property url source: root.path ? "file://" + root.path.split("/").map(encodeURIComponent).join("/") : Music.thumbnail(root.track, root.size > 100 ? 640 : 60)

    function ask() {
        root.path = "";
        if (root.wanted && root.needsFetch)
            Music.requestCover(root.id);
    }
    onIdChanged: root.ask()
    onNeedsFetchChanged: root.ask()
    onWantedChanged: root.ask()
    Component.onCompleted: root.ask()
    Connections {
        target: Music
        function onCoverReady(id, path) {
            if (id === root.id)
                root.path = path;
        }
    }

    implicitWidth: root.size
    implicitHeight: root.size
    radius: root.size > 90 ? Appearance.rounding.small : Appearance.rounding.unsharpenmore
    color: Appearance.colors.colMenuButton

    MaterialSymbol {
        anchors.centerIn: parent
        visible: image.status !== Image.Ready
        text: "music_note"
        iconSize: Math.round(root.size * (root.size > 90 ? 0.2 : 0.65))
        color: Appearance.colors.colOutline
    }
    StyledImage {
        id: image
        anchors.fill: parent
        source: root.source
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(0, Math.ceil(root.size * Screen.devicePixelRatio)) // By the height: pictures of videos are wider
    }
}
