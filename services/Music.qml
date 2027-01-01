pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * The music daemon (scripts/music/musicd.py): local files and YouTube Music in one queue. It runs apart from the shell,
 * so the music survives reloads. It is started the first time the player opens; before that, this only connects to
 * one that already runs.
 */
Singleton {
    id: root

    property bool wanted: false // The player is open, so the daemon should run
    readonly property bool connected: socket.connected

    property var entries: [] // The queue: songs with a uid
    property int currentUid: -1
    readonly property int currentIndex: root.entries.findIndex(entry => entry.uid === root.currentUid)
    readonly property var current: root.entries[root.currentIndex] ?? null
    property bool playing: false
    property bool loading: false
    property real position: 0
    property real duration: 0
    property bool shuffle: false
    property string repeat: "off" // "all", "one"
    property int volume: 100
    property string sleepMode: "" // "", "15m", "30m", "60m", "song"
    property real sleepUntil: 0
    property bool lyricsEnabled: false
    property bool radioMode: false // YouTube Music autoplay queue active
    property bool radioLoading: false
    property real blockedUntil: 0 // When YouTube may be asked again, in seconds since 1970
    property var missing: [] // Programs that are not installed
    property int mpvPid: 0

    property var playlists: []
    property var liked: ({ id: "liked", title: "Liked", count: 0, duration: 0 })
    property var likedIds: []
    property var likedVideos: []
    property var folders: []
    property var cached: []
    property real cachedBytes: 0
    property real cachedLimit: 1073741824
    property int songs: 0
    property bool scanning: false
    property int scanned: 0
    property int scanTotal: 0

    signal notice(string text)
    signal playlistChanged(string id)
    signal libraryChanged()
    signal coverReady(string id, string path)

    onWantedChanged: {
        if (!root.wanted)
            return;
        if (root.connected)
            root.request("opened", null, () => {});
        else
            root.start();
    }

    // Whether an MPRIS player is ours. mpv-mpris names it after the audio client ("Music", in mpv.py); versions that do
    // not can only be told from another mpv by the song.
    function owns(player) {
        const name = player?.dbusName ?? "";
        return root.mpvPid > 0 && (name.startsWith("org.mpris.MediaPlayer2.mpv.Music")
            || (name.startsWith("org.mpris.MediaPlayer2.mpv") && Boolean(root.current) && player.trackTitle === root.current.title));
    }

    // Asking the daemon

    property int lastRequest: 0
    property var waiting: ({}) // id → what to do with the answer
    property var unsent: []

    /**
     * then(result, error) is called with the answer, and error is "" if it worked. Without it, errors are shown as a notice.
     */
    function request(command, values, then) {
        const id = ++root.lastRequest;
        root.waiting[id] = then ?? ((result, error) => {
            if (error)
                root.notice(error);
        });
        const line = JSON.stringify(Object.assign({}, values ?? {}, { id: id, cmd: command })) + "\n";
        if (root.connected) {
            socket.write(line);
            socket.flush();
        } else {
            root.unsent.push(line);
            if (root.wanted)
                root.start();
        }
    }

    function togglePlaying() {
        if (root.connected && root.current)
            root.request("toggle");
    }

    function start() {
        if (!starter.running && !root.connected)
            starter.running = true;
    }

    function receive(message) {
        if (message.id !== undefined) {
            const then = root.waiting[message.id];
            delete root.waiting[message.id];
            then?.(message.result ?? null, message.ok ? "" : message.error);
            return;
        }
        switch (message.event) {
        case "position":
            root.position = message.position;
            break;
        case "state":
            root.playing = message.playing;
            root.loading = message.loading;
            root.position = message.position;
            root.duration = message.duration;
            root.shuffle = message.shuffle;
            root.repeat = message.repeat;
            root.volume = message.volume ?? 100;
            root.sleepMode = message.sleepMode ?? "";
            root.sleepUntil = message.sleepUntil ?? 0;
            root.lyricsEnabled = Boolean(message.lyricsEnabled);
            root.radioMode = Boolean(message.radio);
            root.radioLoading = Boolean(message.radioLoading);
            root.blockedUntil = message.blockedUntil;
            root.mpvPid = message.mpv;
            if (String(root.missing) !== String(message.missing))
                root.missing = message.missing;
            break;
        case "queue":
            root.entries = message.entries;
            root.currentUid = message.current ?? -1;
            break;
        case "playlists":
            root.playlists = message.playlists;
            root.liked = message.liked ?? ({ id: "liked", title: "Liked", count: 0, duration: 0 });
            root.likedIds = message.likedIds ?? [];
            root.likedVideos = message.likedVideos ?? [];
            root.folders = message.folders;
            break;
        case "cached":
            root.cached = message.tracks ?? [];
            root.cachedBytes = message.bytes ?? 0;
            root.cachedLimit = message.limit ?? 1073741824;
            break;
        case "library":
            root.scanning = message.scanning;
            root.scanned = message.done;
            root.scanTotal = message.total;
            root.songs = message.songs;
            if (!message.scanning)
                root.libraryChanged();
            break;
        case "playlist":
            root.playlistChanged(message.id);
            break;
        case "notice":
            root.notice(message.text);
            break;
        }
    }

    readonly property string socketPath: (Quickshell.env("MUSICD_RUNTIME") || Quickshell.env("XDG_RUNTIME_DIR") + "/bogo-music") + "/music.sock"

    Socket {
        id: socket
        path: root.socketPath
        parser: SplitParser {
            onRead: line => {
                let message;
                try {
                    message = JSON.parse(line);
                } catch (error) {
                    console.warn("[Music] Unreadable message:", line.slice(0, 200));
                    return;
                }
                root.receive(message);
            }
        }
        onConnectedChanged: {
            if (connected) {
                if (root.wanted)
                    root.request("opened", null, () => {});
                for (const line of root.unsent)
                    socket.write(line);
                root.unsent = [];
                socket.flush();
                return;
            }
            root.playing = root.loading = false;
            root.mpvPid = 0;
            const unanswered = Object.values(root.waiting);
            root.waiting = {};
            root.unsent = [];
            for (const then of unanswered)
                then(null, Translation.tr("The music player has ended"));
            if (root.wanted)
                restartTimer.restart();
        }
    }
    Timer { // It also ends to start again with changed files
        id: restartTimer
        interval: 400
        onTriggered: if (root.wanted) root.start()
    }

    // Only asks whether it runs: connecting to nothing would be logged as an error
    Process {
        running: true
        command: ["test", "-S", root.socketPath]
        onExited: code => {
            if (code === 0)
                socket.connected = true;
        }
    }
    Process {
        id: starter
        command: ["python3", FileUtils.trimFileProtocol(`${Directories.scriptPath}/music/musicd.py`), "--start"]
        onExited: code => {
            if (code === 0)
                socket.connected = true;
            else
                root.notice(Translation.tr("The music player did not start"));
        }
    }

    // Covers

    property var covers: ({}) // id → path in the cache, "" without one
    function requestCover(id) {
        if (root.covers[id] !== undefined) {
            root.coverReady(id, root.covers[id]);
            return;
        }
        root.request("cover", { key: id }, (path, error) => {
            if (!error)
                root.covers[id] = path;
            root.coverReady(id, path ?? "");
        });
    }

    // A YouTube Music picture in the size it is shown in
    function thumbnail(track, size) {
        return (track?.thumb ?? "").replace(/=w\d+-h\d+/, `=w${size}-h${size}`);
    }

    // Words

    function length(seconds) {
        return seconds > 0 ? StringUtils.friendlyTimeForSeconds(Math.round(seconds)) : "";
    }

    function total(seconds) {
        const minutes = Math.round(seconds / 60);
        return minutes < 60 ? Translation.tr("%1 min").arg(minutes) : Translation.tr("%1 h %2 min").arg(Math.floor(minutes / 60)).arg(minutes % 60);
    }

    function isLiked(track) {
        if (!track)
            return false;
        return root.likedIds.includes(track.id) || (Boolean(track.video) && root.likedVideos.includes(track.video));
    }

    function sourceIcon(track) {
        return track.source === "local" ? "hard_drive" : track.copy ? "download_done" : track.cached ? "offline_pin" : "smart_display";
    }

    function sourceName(track) {
        return track.source === "local" ? Translation.tr("Local file") : track.copy ? Translation.tr("Local copy") : track.cached ? Translation.tr("Cached") : Translation.tr("YouTube Music");
    }

    function formatBytes(bytes) {
        if (bytes >= 1024 * 1024 * 1024)
            return (bytes / (1024 * 1024 * 1024)).toFixed(1) + " GB";
        return Math.round(bytes / (1024 * 1024)) + " MB";
    }

    // Marks each of the searched words
    function highlight(text, query, color) {
        const terms = query.trim().split(/\s+/).filter(term => term).map(term => term.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
        if (terms.length === 0)
            return StringUtils.escapeHtml(text);
        return text.split(new RegExp(`(${terms.join("|")})`, "gi"))
            .map((part, i) => i % 2 ? `<font color="${color}"><b>${StringUtils.escapeHtml(part)}</b></font>` : StringUtils.escapeHtml(part)).join("");
    }
}
