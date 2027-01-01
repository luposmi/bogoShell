pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs.modules.common
import qs.modules.common.functions

// One source, cover request and position clock for the bar and the tray.
Singleton {
    id: root
    readonly property var song: Music.current
    readonly property MprisPlayer player: song ? null : MprisController.activePlayer
    readonly property bool available: !!song || (!!player && player.playbackState !== MprisPlaybackState.Stopped)
    readonly property bool playing: song ? Music.playing : !!player?.isPlaying
    readonly property string title: song?.title || StringUtils.cleanMusicTitle(player?.trackTitle ?? "") || Translation.tr("Media")
    readonly property string artist: song?.artist || player?.trackArtist || player?.identity || ""
    readonly property real duration: song ? Music.duration : player?.length ?? 0
    readonly property real position: song ? Music.position : player?.position ?? 0
    readonly property real progress: duration > 0 ? Math.max(0, Math.min(1, position / duration)) : 0

    Timer {
        running: !!root.player && root.playing && root.duration > 0
        interval: Config.options.resources.updateInterval
        repeat: true
        onTriggered: root.player?.positionChanged()
    }

    function transport(command) {
        if (root.song)
            Music.request(command);
        else if (command === "toggle")
            root.player?.togglePlaying();
        else if (command === "previous")
            root.player?.previous();
        else if (command === "next")
            root.player?.next();
    }

    function seek(seconds) {
        if (root.duration <= 0)
            return;
        const target = Math.max(0, Math.min(root.duration, seconds));
        if (root.song)
            Music.request("seek", { to: target });
        else if (root.player?.canSeek)
            root.player.position = target;
    }

    readonly property string coverId: song && (song.cover || song.copy || song.thumb) ? song.id : ""
    property string path: ""
    onCoverIdChanged: {
        path = "";
        if (coverId)
            Music.requestCover(coverId);
    }
    Connections {
        target: Music
        function onCoverReady(id, path) {
            if (id === root.coverId)
                root.path = path;
        }
    }
    readonly property url artwork: song
        ? (path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : Music.thumbnail(song, 160))
        : player?.trackArtUrl ?? ""
    ColorQuantizer {
        id: palette
        source: root.artwork.toString().startsWith("file://") ? root.artwork : ""
        depth: 3
        rescaleSize: 64
    }
    readonly property color accent: {
        let best = Appearance.colors.colPrimary;
        let score = 0.18;
        for (const swatch of palette.colors) {
            const value = swatch.hslSaturation * (1 - Math.abs(swatch.hslLightness - 0.65));
            if (value > score) {
                best = Qt.hsla(swatch.hslHue, Math.min(0.7, swatch.hslSaturation),
                    Appearance.colors.colMenuSection.hslLightness < 0.5 ? 0.72 : 0.35, 1);
                score = value;
            }
        }
        return best;
    }
    readonly property color ink: playing ? accent : Appearance.colors.colSubtext
}
