pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

/**
 * The music player: playlists, local files and searches on the left, the record that plays and what is next on the right.
 * The music itself is played by a daemon, see services/Music.qml.
 */
Scope {
    id: root

    // The bar supplies its screen on click; keyboard/IPC opens use the focused one.
    property var popupScreen: null
    property bool initialized: false
    Connections {
        target: GlobalStates
        function onMusicPlayerOpenChanged() {
            if (GlobalStates.musicPlayerOpen) {
                root.popupScreen = GlobalStates.musicPlayerScreen
                    || Quickshell.screens.find(screen => screen.name === Hyprland.focusedMonitor?.name) || null;
                root.initialized = true;
            }
            Music.wanted = GlobalStates.musicPlayerOpen;
        }
    }

    LazyLoader {
        id: loader
        active: root.initialized || GlobalStates.musicPlayerOpen
        component: PanelWindow {
            id: panelWindow
            visible: GlobalStates.musicPlayerOpen
            screen: root.popupScreen
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"
            implicitWidth: Math.min(878, (screen?.width || 1920) - Appearance.sizes.verticalBarWidth - 40)
            implicitHeight: Math.min(864, (screen?.height || 1200) - 40)
            WlrLayershell.namespace: "quickshell:musicPlayer"
            WlrLayershell.layer: MenuFocus.layer(panelWindow)
            WlrLayershell.keyboardFocus: MenuFocus.keyboardFocus(panelWindow)
            anchors {
                top: true
                left: !Config.options.bar.bottom
                right: Config.options.bar.bottom
            }
            margins {
                top: 20
                left: Appearance.sizes.verticalBarWidth + 20
                right: Appearance.sizes.verticalBarWidth + 20
            }

            function syncVisibilityState() {
                MenuFocus.track(panelWindow, visible);
                if (visible) {
                    GlobalFocusGrab.addDismissable(panelWindow);
                    controller.opened();
                    Qt.callLater(() => controller.forceActiveFocus());
                } else {
                    GlobalFocusGrab.removeDismissable(panelWindow);
                    controller.stopTyping();
                }
            }

            Component.onCompleted: syncVisibilityState()
            onVisibleChanged: syncVisibilityState()
            Component.onDestruction: {
                MenuFocus.remove(panelWindow);
                GlobalFocusGrab.removeDismissable(panelWindow);
            }
            Connections {
                target: GlobalFocusGrab
                function onDismissed() { GlobalStates.musicPlayerOpen = false; }
            }

            Rectangle {
                id: controller
                objectName: "musicController"
                anchors.fill: parent
                radius: Appearance.rounding.normal
                color: Appearance.colors.colMenuWindow
                border.width: 1
                border.color: Appearance.colors.colMenuBorder
                clip: true
                focus: true

                MenuShade {
                    radius: controller.radius
                }

                // What the left side shows: "queue", "playlists", "playlist" (an open one), "local", "cached" or "search"
                property string view: ""
                property string viewBefore: "" // Where a search goes back to
                property string typing: "" // "search", or "link" for a playlist to add
                property string query: ""
                property var found: ({ local: [], cached: [], playlists: [] })
                property string askedOnline: "" // The query YouTube Music was asked for
                property bool askingOnline: false
                property string onlineError: ""
                property var foundOnline: []
                property var open: null // The open playlist or folder: { id, name, tracks }
                property var groups: [] // Local files
                property string groupBy: "folder"
                property var collapsed: ({})
                property int selected: -1
                property bool chosen: false // Moved the selection since the last letter
                property var places: ({}) // view → key of its selected row
                property string notice: ""
                property bool showLyrics: false
                property string lyricsTrackId: ""
                property bool lyricsLoading: false
                property string lyricsStatus: "" // "disabled", "ok", "instrumental", "not_found", "error"
                property var lyricsSynced: []
                property string lyricsPlain: ""
                property string lyricsError: ""
                property real sleepNow: Date.now() / 1000

                readonly property var rows: controller.listRows()
                readonly property var row: controller.rows[controller.selected] ?? null
                readonly property bool listFocused: controller.typing === "" || controller.chosen
                readonly property string link: controller.linkIn(controller.query)
                readonly property bool paused: Music.blockedUntil > 0
                readonly property string sleepLabel: {
                    if (Music.sleepMode === "song")
                        return Translation.tr("1 song");
                    if (Music.sleepUntil > 0) {
                        const mins = Math.max(1, Math.ceil((Music.sleepUntil - controller.sleepNow) / 60));
                        return Translation.tr("%1m").arg(mins);
                    }
                    return "";
                }
                readonly property int activeLyricIndex: {
                    if (!controller.lyricsSynced || controller.lyricsSynced.length === 0)
                        return -1;
                    const pos = Music.position + 0.25;
                    let idx = -1;
                    for (let i = 0; i < controller.lyricsSynced.length; i++) {
                        if (controller.lyricsSynced[i].time <= pos)
                            idx = i;
                        else
                            break;
                    }
                    return idx;
                }
                // Another player with something to show, such as a browser
                readonly property MprisPlayer otherPlayer: MprisController.players.find(player => !Music.owns(player) && player.trackTitle && player.isPlaying)
                    ?? MprisController.players.find(player => !Music.owns(player) && player.trackTitle) ?? null

                function opened() {
                    controller.notice = "";
                    if (controller.view === "" || (controller.view === "queue" && Music.entries.length === 0))
                        controller.show(Music.entries.length > 0 ? "queue" : Music.playlists.length > 0 ? "playlists" : "local");
                    else
                        controller.show(controller.view);
                    if (controller.view === "queue")
                        controller.selectCurrent();
                }

                // Lists

                function songRows(section, tracks) {
                    return tracks.map((track, i) => ({ type: "track", key: section + track.id, section: section, track: track, at: i }));
                }

                function listRows() {
                    switch (view) {
                    case "queue":
                        return Music.entries.map((entry, i) => ({ type: "track", key: "q" + entry.uid, section: "queue", track: entry, at: i }));
                    case "playlists":
                        return [
                            ...(Music.liked.count > 0 ? [
                                { type: "header", key: "h0", icon: "favorite", name: Translation.tr("Saved"), count: "" },
                                { type: "list", key: "lliked", id: "liked", name: Translation.tr("Liked"), note: "", count: Music.liked.count,
                                    duration: Music.liked.duration, icon: "favorite", cover: null }
                            ] : []),
                            { type: "header", key: "h1", icon: "smart_display", name: "YouTube Music", count: String(Music.playlists.length || "") },
                            ...Music.playlists.map(list => ({ type: "list", key: "l" + list.id, id: list.id, name: list.title, note: list.author, count: list.count,
                                duration: list.duration, icon: "queue_music", cover: list.thumb ? { id: "l" + list.id, source: "ytm", thumb: list.thumb } : null })),
                            { type: "action", key: "add", icon: "add_link", hint: "t", name: Translation.tr("Add a playlist by its link"), run: () => controller.startLink() },
                            ...(Music.folders.length > 0 ? [{ type: "header", key: "h2", icon: "hard_drive", name: Translation.tr("Folders"), count: String(Music.folders.length) }] : []),
                            ...Music.folders.map(folder => ({ type: "list", key: "d" + folder.name, folder: folder.name, name: folder.name || Translation.tr("Music"), note: "",
                                count: folder.count, duration: folder.duration, icon: "folder", cover: folder.first ? { id: folder.first, source: "local", cover: true } : null }))
                        ];
                    case "playlist":
                        return songRows("list", open?.tracks ?? []);
                    case "local":
                        if (groupBy === "title")
                            return songRows("title", groups[0]?.tracks ?? []);
                        return [].concat(...groups.map(group => {
                            const closed = Boolean(collapsed[groupBy + group.name]);
                            return [{ type: "header", key: "g" + group.name, icon: groupBy === "artist" ? "person" : closed ? "folder" : "folder_open", group: group, closed: closed,
                                name: group.name || (groupBy === "artist" ? Translation.tr("Unknown Artist") : Translation.tr("Music")), count: String(group.tracks.length) },
                                ...(closed ? [] : songRows("g" + group.name + "/", group.tracks).map(row => Object.assign(row, { group: group })))];
                        }));
                    case "cached":
                        return songRows("cached", Music.cached);
                    case "search":
                        return searchRows();
                    }
                    return [];
                }

                function searchRows() {
                    const text = query.trim();
                    if (!text)
                        return [];
                    if (link)
                        return [{ type: "action", key: "link", icon: "playlist_add", hint: "Enter", name: Translation.tr("Add this playlist"), run: () => controller.addLink(controller.query) }];
                    const result = [];
                    const section = (key, icon, name, tracks) => {
                        if (tracks && tracks.length > 0)
                            result.push({ type: "header", key: "h" + key, icon: icon, name: name, count: String(tracks.length) }, ...songRows(key, tracks));
                    };
                    section("mine", "hard_drive", Translation.tr("Your music"), found.local);
                    section("cached", "offline_pin", Translation.tr("Cached"), found.cached);
                    section("lists", "queue_music", Translation.tr("In your playlists"), found.playlists);
                    if (askedOnline !== text) {
                        result.push({ type: "action", key: "ask", icon: "smart_display", hint: result.length === 0 ? "Enter" : "⇧Enter",
                            name: Translation.tr("Search YouTube Music for “%1”").arg(text), run: () => controller.askOnline() });
                    } else if (askingOnline || onlineError || foundOnline.length === 0) {
                        result.push({ type: "header", key: "hnet", icon: "smart_display", name: "YouTube Music", count: "" },
                            { type: "note", key: "note", icon: askingOnline ? "hourglass_top" : "info",
                                name: askingOnline ? Translation.tr("Searching …") : onlineError || Translation.tr("Nothing found") });
                    } else {
                        section("net", "smart_display", "YouTube Music", foundOnline);
                    }
                    return result;
                }

                function canSelect(row) {
                    return Boolean(row) && (row.type === "track" || row.type === "list" || row.type === "action" || Boolean(row.group));
                }

                // The same row again after the list has changed, or the one that took its place
                property string selectedKey: ""
                property real keptY: 0
                onRowsChanged: controller.reselect()
                function reselect() {
                    let at = rows.findIndex(row => row.key === selectedKey);
                    if (at < 0) {
                        at = Math.max(0, Math.min(selected, rows.length - 1));
                        while (at < rows.length && !canSelect(rows[at]))
                            at++;
                        if (at >= rows.length)
                            at = rows.map(row => canSelect(row)).lastIndexOf(true);
                    }
                    setSelected(at);
                }
                function setSelected(at) {
                    selected = at;
                    selectedKey = rows[at]?.key ?? "";
                    if (selectedKey)
                        places[view === "playlist" ? "playlist" + (open?.id ?? "") : view] = selectedKey;
                    list.reveal();
                }
                function select(at) {
                    if (!canSelect(rows[at]))
                        return;
                    chosen = true;
                    setSelected(at);
                }
                function selectFirst() {
                    selected = -1;
                    selectedKey = "";
                    reselect();
                }
                function selectCurrent() {
                    const at = rows.findIndex(row => row.type === "track" && (view === "queue" ? row.track.uid === Music.currentUid : row.track.id === Music.current?.id));
                    if (at >= 0)
                        setSelected(at);
                }
                function move(by) {
                    const count = rows.length;
                    let at = selected;
                    for (let i = 0; i < count; i++) {
                        at = (at + by + count) % count;
                        if (canSelect(rows[at]))
                            return select(at);
                    }
                }
                function page(by) {
                    let at = Math.max(0, Math.min(rows.length - 1, selected + by));
                    const step = by > 0 ? -1 : 1;
                    while (rows[at] && !canSelect(rows[at]) && at !== selected)
                        at += step;
                    select(at);
                }
                // To the first row below the next or previous header
                function jumpSection(by) {
                    const headers = rows.map((row, i) => row.type === "header" ? i : -1).filter(i => i >= 0);
                    if (headers.length === 0)
                        return;
                    const now = headers.filter(i => i <= selected).length - 1;
                    const header = headers[(now + by + headers.length) % headers.length];
                    select(canSelect(rows[header]) ? header : header + 1);
                }

                // Views

                function show(name) {
                    stopTyping();
                    chosen = false;
                    view = name;
                    selectedKey = places[name === "playlist" ? "playlist" + (open?.id ?? "") : name] ?? "";
                    selected = -1;
                    reselect();
                    list.reveal(true);
                    if (name === "local")
                        loadLocal();
                }

                function loadLocal() {
                    const by = groupBy;
                    Music.request("local", { by: by }, (groups, error) => {
                        if (!error && by === controller.groupBy)
                            controller.groups = groups;
                    });
                }

                function setGroupBy(by) {
                    groupBy = by;
                    groups = [];
                    selectedKey = "";
                    loadLocal();
                }

                function toggleGroup(row, closed) {
                    const name = groupBy + row.group.name;
                    const key = "g" + row.group.name;
                    const next = Object.assign({}, collapsed);
                    next[name] = closed ?? !next[name];
                    selectedKey = key;
                    collapsed = next;
                }

                function loadPlaylist(id) {
                    Music.request("playlist", { key: id }, (tracks, error) => {
                        if (error)
                            controller.say(error);
                        else if (controller.open?.id === id)
                            controller.open = Object.assign({}, controller.open, { tracks: tracks });
                    });
                }

                // Calls then(tracks) for a playlist or folder
                function withTracks(row, then) {
                    if (row.folder !== undefined)
                        Music.request("local", { by: "folder" }, (groups, error) => then(groups?.find(group => group.name === row.folder)?.tracks ?? []));
                    else
                        Music.request("playlist", { key: row.id }, (tracks, error) => then(tracks ?? []));
                }

                function openList(row) {
                    const id = row.id ?? "folder:" + row.folder;
                    open = { id: id, name: row.name, tracks: [] };
                    show("playlist");
                    withTracks(row, tracks => {
                        if (controller.open?.id !== id)
                            return;
                        controller.selectedKey = controller.places["playlist" + id] ?? "";
                        controller.open = { id: id, name: row.name, tracks: tracks };
                        controller.selectCurrent();
                    });
                }

                Connections {
                    target: Music
                    function onNotice(text) { controller.say(text); }
                    function onLibraryChanged() {
                        if (controller.view === "local")
                            controller.loadLocal();
                        if (controller.view === "search")
                            controller.findOffline();
                    }
                    function onPlaylistChanged(id) {
                        if (controller.open?.id === id)
                            controller.loadPlaylist(id);
                    }
                    function onCurrentChanged() {
                        if (controller.showLyrics)
                            controller.loadLyrics(true);
                    }
                    function onLyricsEnabledChanged() {
                        if (controller.showLyrics && Music.lyricsEnabled)
                            controller.loadLyrics(true);
                    }
                }

                Timer {
                    interval: 15000
                    running: Music.sleepUntil > 0 && panelWindow.visible
                    repeat: true
                    onTriggered: controller.sleepNow = Date.now() / 1000
                }

                function loadLyrics(force) {
                    const id = Music.current?.id ?? "";
                    if (!id) {
                        lyricsTrackId = "";
                        lyricsLoading = false;
                        lyricsStatus = "";
                        lyricsSynced = [];
                        lyricsPlain = "";
                        lyricsError = "";
                        return;
                    }
                    if (!Music.lyricsEnabled) {
                        lyricsTrackId = id;
                        lyricsLoading = false;
                        lyricsStatus = "disabled";
                        lyricsSynced = [];
                        lyricsPlain = "";
                        lyricsError = "";
                        return;
                    }
                    if (!force && lyricsTrackId === id && (lyricsLoading || lyricsStatus !== ""))
                        return;
                    lyricsTrackId = id;
                    lyricsLoading = true;
                    lyricsStatus = "";
                    lyricsSynced = [];
                    lyricsPlain = "";
                    lyricsError = "";
                    Music.request("lyrics", { key: id }, (result, error) => {
                        if (controller.lyricsTrackId !== id)
                            return;
                        controller.lyricsLoading = false;
                        if (error || !result) {
                            controller.lyricsStatus = "error";
                            controller.lyricsError = error || Translation.tr("Could not load lyrics");
                            return;
                        }
                        controller.lyricsStatus = result.status ?? "";
                        controller.lyricsSynced = result.synced ?? [];
                        controller.lyricsPlain = result.plain ?? "";
                        controller.lyricsError = result.error ?? "";
                    });
                }

                function toggleLyrics() {
                    showLyrics = !showLyrics;
                    if (showLyrics)
                        loadLyrics(false);
                }

                function enableLyrics() {
                    Music.request("lyrics_enable", { on: true }, (enabled, error) => {
                        if (error)
                            controller.say(error);
                        else
                            controller.loadLyrics(true);
                    });
                }

                function say(text) {
                    notice = text;
                    noticeTimer.restart();
                }
                Timer {
                    id: noticeTimer
                    interval: 5000
                    onTriggered: controller.notice = ""
                }

                // Searching and typing

                function startSearch() {
                    if (view !== "search") {
                        viewBefore = view;
                        query = "";
                        input.text = "";
                        show("search");
                    }
                    typing = "search";
                    chosen = false;
                    input.forceActiveFocus();
                    input.cursorPosition = input.text.length;
                }

                function startLink() {
                    if (view !== "playlists")
                        show("playlists");
                    typing = "link";
                    input.text = "";
                    input.forceActiveFocus();
                }

                function stopTyping() {
                    if (typing === "link")
                        input.text = query;
                    typing = "";
                    controller.forceActiveFocus();
                }

                function typed(text) {
                    if (typing !== "search" || text === query)
                        return;
                    query = text;
                    chosen = false;
                    findOffline();
                }

                function findOffline() {
                    const text = query;
                    Music.request("search", { query: text }, (result, error) => {
                        if (error || text !== controller.query)
                            return;
                        const top = !controller.chosen;
                        controller.found = result;
                        if (top)
                            controller.selectFirst();
                    });
                }

                function askOnline() {
                    const text = query.trim();
                    if (!text)
                        return;
                    askedOnline = text;
                    askingOnline = true;
                    onlineError = "";
                    foundOnline = [];
                    stopTyping();
                    Music.request("search_online", { query: text }, (tracks, error) => {
                        if (controller.askedOnline !== text)
                            return;
                        controller.askingOnline = false;
                        controller.onlineError = error;
                        controller.foundOnline = tracks ?? [];
                        if (error)
                            Qt.callLater(() => controller.askedOnline === text && controller.say(error));
                        else if (!controller.chosen)
                            controller.selectOnline();
                    });
                }
                // The first song that was not there before
                function selectOnline() {
                    const at = rows.findIndex(row => row.section === "net");
                    if (at >= 0 && view === "search")
                        setSelected(at);
                }

                function linkIn(text) {
                    return /^\S*(?:youtube\.com|youtu\.be)\/\S*(?:[?&]list=|browse\/(?:VL|MPREb_))\S+$/.test(text.trim()) ? text.trim() : "";
                }

                function addLink(text) {
                    if (!text.trim())
                        return stopTyping();
                    say(Translation.tr("Reading the playlist …"));
                    Music.request("playlist_add", { link: text.trim() }, (result, error) => {
                        if (error)
                            return controller.say(error);
                        controller.notice = "";
                        controller.places.playlists = "l" + result.id;
                        controller.show("playlists");
                    });
                    stopTyping();
                }

                function submit(forceOnline) {
                    if (typing === "link")
                        return addLink(input.text);
                    if (forceOnline && query.trim())
                        return askOnline();
                    if (chosen && row)
                        return activate(row, false);
                    if (link)
                        return addLink(query);
                    const offlineEmpty = (found.local?.length ?? 0) === 0 && (found.cached?.length ?? 0) === 0 && (found.playlists?.length ?? 0) === 0;
                    if (offlineEmpty && query.trim() && askedOnline !== query.trim())
                        return askOnline();
                    if (query.trim())
                        stopTyping();
                }

                function goBack() {
                    if (typing === "link")
                        stopTyping();
                    else if (view === "search")
                        show(viewBefore || "queue");
                    else if (view === "playlist")
                        show("playlists");
                    else
                        GlobalStates.musicPlayerOpen = false;
                }

                // Playing

                function ids(tracks) {
                    return tracks.map(track => track.id);
                }

                function activate(row, all) {
                    if (!row)
                        return;
                    if (row.type === "action")
                        return row.run();
                    if (row.type === "list") {
                        if (all)
                            withTracks(row, tracks => Music.request("play", { ids: controller.ids(tracks) }));
                        else
                            openList(row);
                        return;
                    }
                    if (row.type === "header") {
                        if (all)
                            Music.request("play", { ids: ids(row.group.tracks) });
                        else
                            toggleGroup(row);
                        return;
                    }
                    if (row.type !== "track")
                        return;
                    if (view === "queue")
                        Music.request("jump", { uid: row.track.uid });
                    else if (view === "search") {
                        if (Music.radioMode && row.track.video)
                            Music.request("play_radio", { key: row.track.id });
                        else
                            Music.request("play_next", { ids: [row.track.id] });
                    } else
                        Music.request("play", { ids: ids(row.group?.tracks ?? rows.map(other => other.track)), start: all ? null : row.at });
                }

                function startRadio(row) {
                    const track = row?.type === "track" ? row.track : Music.current;
                    if (!track)
                        return;
                    if (!track.video) {
                        say(Translation.tr("No YouTube link for this local song"));
                        return;
                    }
                    Music.request("play_radio", { key: track.id });
                    say(Translation.tr("Autoplay from “%1”").arg(track.title));
                }

                function toggleLike(row) {
                    const track = row?.type === "track" ? row.track : Music.current;
                    if (!track)
                        return;
                    Music.request("like", { key: track.id }, (result, error) => {
                        if (error)
                            controller.say(error);
                        else if (result)
                            controller.say(result.liked ? Translation.tr("Liked “%1”").arg(result.title) : Translation.tr("Unliked “%1”").arg(result.title));
                    });
                }

                function keepRow(row) {
                    const track = row?.type === "track" && (view === "cached" || row.track.cached) && row.track.video
                        ? row.track
                        : (Music.current?.cached && Music.current?.video ? Music.current : null);
                    if (!track) {
                        say(Translation.tr("Select a cached song to save to ~/Music"));
                        return;
                    }
                    say(Translation.tr("Saving “%1” to ~/Music …").arg(track.title));
                    Music.request("cache_keep", { video: track.video }, (result, error) => {
                        controller.say(error || Translation.tr("Saved “%1” to ~/Music").arg(result?.title ?? track.title));
                    });
                }

                function adjustVolume(by) {
                    Music.request("volume", { by: by }, (level, error) => {
                        controller.say(error || Translation.tr("Volume %1%").arg(level));
                    });
                }

                function cycleSleep() {
                    Music.request("sleep", null, (result, error) => {
                        if (error)
                            return controller.say(error);
                        controller.sleepNow = Date.now() / 1000;
                        const labels = {
                            "15m": Translation.tr("Sleep timer: 15 min"),
                            "30m": Translation.tr("Sleep timer: 30 min"),
                            "60m": Translation.tr("Sleep timer: 60 min"),
                            "song": Translation.tr("Sleep timer: end of song"),
                            "": Translation.tr("Sleep timer off")
                        };
                        controller.say(labels[result?.mode ?? ""] ?? Translation.tr("Sleep timer off"));
                    });
                }

                function addToQueue(row) {
                    const add = (tracks, name) => Music.request("add", { ids: controller.ids(tracks) }, (count, error) =>
                        controller.say(error || (count === 1 ? Translation.tr("Added “%1” to the queue").arg(name) : Translation.tr("Added %1 songs to the queue").arg(count))));
                    if (row?.type === "track")
                        add([row.track], row.track.title);
                    else if (row?.type === "list")
                        withTracks(row, tracks => add(tracks, tracks[0]?.title ?? ""));
                    else if (row?.group)
                        add(row.group.tracks, row.group.tracks[0].title);
                }

                function removeRow(row) {
                    if (view === "queue" && row?.type === "track") {
                        Music.request("remove", { uid: row.track.uid });
                    } else if (view === "cached" && row?.type === "track" && row.track.video) {
                        Music.request("cache_remove", { video: row.track.video });
                        say(Translation.tr("Removed “%1” from cache").arg(row.track.title));
                    } else if (view === "playlist" && open?.id === "liked" && row?.type === "track") {
                        toggleLike(row);
                    } else if (view === "playlists" && row?.id && row.id !== "liked") {
                        Music.request("playlist_remove", { key: row.id });
                        say(Translation.tr("Removed “%1”. u brings it back.").arg(row.name));
                    }
                }

                function refresh() {
                    const id = view === "playlist" ? open?.id : row?.id;
                    if (id && id !== "liked" && !String(id).startsWith("folder:")) {
                        say(Translation.tr("Reading the playlist …"));
                        Music.request("playlist_refresh", { key: id }, (result, error) => controller.say(error || Translation.tr("The playlist is up to date")));
                    }
                }

                // Keys

                function typingKey(event) {
                    const control = event.modifiers & Qt.ControlModifier;
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    if (event.key === Qt.Key_Escape) {
                        goBack();
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        submit(shift);
                    } else if (event.key === Qt.Key_Down || (control && (event.key === Qt.Key_N || event.key === Qt.Key_J))) {
                        chosen ? move(1) : select(selected); // First onto the row that is there already
                    } else if (event.key === Qt.Key_Up || (control && (event.key === Qt.Key_P || event.key === Qt.Key_K))) {
                        move(-1);
                    } else if (typing === "search" && event.key === Qt.Key_Tab) {
                        Music.request("set_radio", { on: !Music.radioMode });
                    } else if (input.text === "" && event.key === Qt.Key_Backspace) {
                        goBack();
                    } else if (control && event.key === Qt.Key_U) {
                        input.text = "";
                    } else {
                        return false;
                    }
                    return true;
                }

                function pressKey(event) {
                    if (typing !== "")
                        return typingKey(event);
                    const shift = Boolean(event.modifiers & Qt.ShiftModifier);
                    if (event.modifiers & Qt.ControlModifier) {
                        if (event.key === Qt.Key_N)
                            move(1);
                        else if (event.key === Qt.Key_P)
                            move(-1);
                        else
                            return false;
                        return true;
                    }
                    if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier))
                        return false;
                    switch (event.key) {
                    case Qt.Key_Escape:
                    case Qt.Key_Backspace: goBack(); return true;
                    case Qt.Key_Return:
                    case Qt.Key_Enter: activate(row, shift); return true;
                    case Qt.Key_Down: move(1); return true;
                    case Qt.Key_Up: move(-1); return true;
                    case Qt.Key_PageDown: page(12); return true;
                    case Qt.Key_PageUp: page(-12); return true;
                    case Qt.Key_Home: page(-rows.length); return true;
                    case Qt.Key_End: page(rows.length); return true;
                    case Qt.Key_Tab:
                        if (view === "search")
                            Music.request("set_radio", { on: !Music.radioMode });
                        else
                            jumpSection(1);
                        return true;
                    case Qt.Key_Backtab: jumpSection(view === "search" ? 1 : -1); return true;
                    case Qt.Key_Delete: removeRow(row); return true;
                    case Qt.Key_Space: Music.request("toggle"); return true;
                    }
                    // Letters by the shift key, so that Caps Lock does not matter
                    const key = /^[a-z]$/i.test(event.text) ? (shift ? event.text.toUpperCase() : event.text.toLowerCase()) : event.text;
                    switch (key) {
                    case "/": startSearch(); break;
                    case "q":
                        show("queue");
                        selectCurrent();
                        break;
                    case "p": show("playlists"); break;
                    case "f": show("local"); break;
                    case "c": show("cached"); break;
                    case "g": page(-rows.length); break;
                    case "G": page(rows.length); break;
                    case "v":
                        if (view === "local")
                            setGroupBy(groupBy === "folder" ? "artist" : groupBy === "artist" ? "title" : "folder");
                        break;
                    case "j": move(1); break;
                    case "k": move(-1); break;
                    case "h":
                        if (row?.group)
                            toggleGroup(row, true);
                        else if (view === "playlist")
                            goBack();
                        break;
                    case "l":
                        if (row?.type === "header" && row.group)
                            toggleGroup(row, false);
                        else if (row?.type === "list")
                            openList(row);
                        break;
                    case "J":
                    case "K":
                        if (view === "queue" && row)
                            Music.request("move", { uid: row.track.uid, by: key === "J" ? 1 : -1 });
                        break;
                    case "a": addToQueue(row); break;
                    case "A": startRadio(row); break;
                    case "e": toggleLike(row); break;
                    case "w": keepRow(row); break;
                    case "y": toggleLyrics(); break;
                    case "z": cycleSleep(); break;
                    case "-": adjustVolume(-5); break;
                    case "=":
                    case "+": adjustVolume(5); break;
                    case "x": removeRow(row); break;
                    case "X": Music.request("clear"); break;
                    case "u": Music.request("undo", null, (done, error) => controller.say(error || (done ? Translation.tr("Undone") : Translation.tr("Nothing to undo")))); break;
                    case "b": Music.request("previous"); break;
                    case "n": Music.request("next"); break;
                    case "s": Music.request("shuffle"); break;
                    case "r": Music.request("repeat"); break;
                    case "R": refresh(); break;
                    case ",": Music.request("seek", { by: -5 }); break;
                    case ".": Music.request("seek", { by: 5 }); break;
                    case "t": startLink(); break;
                    case "o": otherPlayer?.togglePlaying(); break;
                    default: return false;
                    }
                    return true;
                }
                Keys.onPressed: event => event.accepted = controller.pressKey(event)

                // "⇧" stands for the shift arrow
                function keyHints() {
                    const escape = ["Esc", view === "search" || view === "playlist" ? Translation.tr("Back") : Translation.tr("Close")];
                    if (typing === "link")
                        return [["Enter", Translation.tr("Add")], ["Ctrl+V", Translation.tr("Paste")], ["Esc", Translation.tr("Cancel")]];
                    if (typing === "search") {
                        const offlineEmpty = (found.local?.length ?? 0) === 0 && (found.cached?.length ?? 0) === 0 && (found.playlists?.length ?? 0) === 0;
                        const ask = offlineEmpty && query.trim() && askedOnline !== query.trim() && !chosen;
                        return [["Enter", link ? Translation.tr("Add playlist") : chosen ? Translation.tr("Play") : ask ? Translation.tr("Search YouTube Music") : Translation.tr("To the results")],
                            ...(query.trim() && !ask ? [["⇧Enter", Translation.tr("YouTube Music")]] : []),
                            ["↑↓", Translation.tr("Move")], ["Tab", Music.radioMode ? Translation.tr("Normal queue") : Translation.tr("YT autoplay")],
                            ["Ctrl+U", Translation.tr("Clear")], ["Esc", Translation.tr("Back")]];
                    }
                    const keys = [["Space", Music.playing ? Translation.tr("Pause") : Translation.tr("Play")], ["b n", Translation.tr("Skip")]];
                    const add = ["a", Translation.tr("Add to queue")];
                    switch (view) {
                    case "queue":
                        if (rows.length === 0)
                            return [["u", Translation.tr("Undo")], escape];
                        return [["Enter", Translation.tr("Play")], ["x", Translation.tr("Remove")], ["⇧j k", Translation.tr("Reorder")], ["⇧x", Translation.tr("Clear")],
                            ["u", Translation.tr("Undo")], ...keys, ["s r", Translation.tr("Shuffle, repeat")], escape];
                    case "playlists":
                        return [["Enter", Translation.tr("Open")], ["⇧Enter", Translation.tr("Play")], add, ["t", Translation.tr("Add link")],
                            ...(row?.id && row.id !== "liked" ? [["x", Translation.tr("Remove")], ["⇧r", Translation.tr("Refresh")]] : []), ...keys.slice(0, 1), escape];
                    case "local":
                        return [["Enter", row?.type === "header" ? (row.closed ? Translation.tr("Unfold") : Translation.tr("Fold")) : Translation.tr("Play")],
                            ...(groupBy === "title" ? [] : [["⇧Enter", Translation.tr("Play all")]]), add, ["v", Translation.tr("Group by")], ...keys, escape];
                    case "cached":
                        return [["Enter", Translation.tr("Play")], ["w", Translation.tr("Save")], add, ["x", Translation.tr("Remove")], ...keys, escape];
                    case "search":
                        return [["Enter", Translation.tr("Play")], add,
                            ["Tab", Music.radioMode ? Translation.tr("Normal queue") : Translation.tr("YT autoplay")],
                            ["/", Translation.tr("Edit search")], ...keys.slice(0, 1), escape];
                    }
                    return [["Enter", Translation.tr("Play")], ["⇧Enter", Translation.tr("Play all")], add, ...(open?.id === "liked" ? [["x", Translation.tr("Unlike")]] : []), ...keys, ["s r", Translation.tr("Shuffle, repeat")], escape];
                }

                readonly property string titleIcon: view === "search" ? "search" : view === "local" ? "hard_drive"
                    : view === "cached" ? "offline_pin" : view === "playlists" ? "library_music"
                    : view === "playlist" && open?.id.startsWith("folder:") ? "folder_open" : "queue_music"
                readonly property string titleText: view === "local" ? Translation.tr("Local files")
                    : view === "cached" ? Translation.tr("Cached") : view === "playlists" ? Translation.tr("Playlists")
                    : view === "playlist" ? open?.name ?? "" : Translation.tr("Queue")
                readonly property int songCount: rows.reduce((sum, row) => sum + (row.type === "track"), 0)
                readonly property string countText: view === "playlists" ? "" : view === "local" ? String(groups.reduce((sum, group) => sum + group.tracks.length, 0))
                    : view === "search" && songCount === 0 ? "" : String(songCount)
                readonly property string sideText: {
                    if (view === "local" && Music.scanning && Music.scanTotal > 0)
                        return Translation.tr("Reading %1 of %2").arg(Music.scanned).arg(Music.scanTotal);
                    if (view === "cached" && Music.cachedBytes > 0)
                        return `${Music.formatBytes(Music.cachedBytes)} / ${Music.formatBytes(Music.cachedLimit)}`;
                    if (view === "playlist" && open)
                        return Music.total(open.tracks.reduce((sum, track) => sum + track.duration, 0));
                    if (view === "queue" && Music.currentIndex >= 0)
                        return Translation.tr("%1 left").arg(Music.total(Math.max(0, Music.entries.slice(Music.currentIndex).reduce((sum, track) => sum + track.duration, 0) - Music.position)));
                    return "";
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 9

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 46
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colMenuSection

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 14
                                rightMargin: 12
                            }
                            spacing: 11

                            MaterialSymbol {
                                text: "music_note"
                                iconSize: 21
                                fill: 1
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                text: Translation.tr("Music")
                                font.pixelSize: Appearance.font.pixelSize.large
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer0
                            }
                            Row {
                                Layout.leftMargin: 2
                                spacing: 0
                                Repeater {
                                    model: [["/", Translation.tr("Search"), "search"], ["q", Translation.tr("Queue"), "queue"], ["p", Translation.tr("Playlists"), "playlists"], ["f", Translation.tr("Local"), "local"], ["c", Translation.tr("Cached"), "cached"]]
                                    delegate: Rectangle {
                                        id: pill
                                        required property var modelData
                                        readonly property bool active: controller.view === pill.modelData[2] || (pill.modelData[2] === "playlists" && controller.view === "playlist")
                                        objectName: pill.modelData[2] === "search" ? "searchPill" : "pill-" + pill.modelData[2]
                                        implicitWidth: pillHint.implicitWidth + 14
                                        implicitHeight: 24
                                        radius: Appearance.rounding.verysmall
                                        color: pill.active ? ColorUtils.transparentize(Appearance.colors.colPrimary, pillMouse.containsMouse ? 0.76 : 0.84)
                                            : pillMouse.pressed ? Appearance.colors.colLayer1Active : pillMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                                        border.width: pill.active ? 1 : 0
                                        border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, pillMouse.containsMouse ? 0.25 : 0.45)
                                        Behavior on color {
                                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                        }
                                        KeyHint {
                                            id: pillHint
                                            anchors.centerIn: parent
                                            key: pill.modelData[0]
                                            label: pill.modelData[1]
                                            keyColor: pill.active ? Appearance.colors.colPrimary : pillMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colOnSurfaceVariant
                                            labelColor: pill.active || pillMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                                            opacity: pill.active || pillMouse.containsMouse ? 1 : 0.85
                                        }
                                        MouseArea {
                                            id: pillMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (pill.modelData[2] === "search") {
                                                    controller.startSearch();
                                                } else {
                                                    controller.show(pill.modelData[2]);
                                                    if (controller.view === "queue")
                                                        controller.selectCurrent();
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Item {
                                visible: !input.shown
                                Layout.fillWidth: true
                            }
                            StyledText {
                                visible: controller.view === "playlist" && !input.shown
                                Layout.maximumWidth: 200
                                text: controller.titleText
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer0
                            }
                            Rectangle {
                                visible: input.shown
                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: Appearance.rounding.verysmall
                                color: Appearance.colors.colMenuButton
                                border.width: 1
                                border.color: ColorUtils.transparentize(controller.typing !== "" ? Appearance.colors.colPrimary : Appearance.colors.colOutline, controller.typing !== "" ? 0.35 : 0.75)
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 10
                                    spacing: 8
                                    MaterialSymbol {
                                        text: controller.typing === "link" ? "add_link" : "search"
                                        iconSize: 17
                                        color: Appearance.colors.colPrimary
                                    }
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 100
                                        implicitHeight: 26
                                        clip: true
                                        StyledTextInput {
                                            id: input
                                            objectName: "musicInput"
                                            readonly property bool shown: controller.view === "search" || controller.typing === "link"
                                            anchors.fill: parent
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.Bold
                                            color: Appearance.colors.colOnLayer0
                                            readOnly: controller.typing === ""
                                            activeFocusOnPress: false
                                            selectByMouse: true
                                            onTextChanged: controller.typed(text)
                                            Keys.onPressed: event => event.accepted = controller.typingKey(event)
                                            // A click on a greyed out window or its shade can take the focus from it
                                            onActiveFocusChanged: {
                                                if (!activeFocus && controller.typing !== "" && controller.activeFocus)
                                                    forceActiveFocus();
                                            }
                                        }
                                        StyledText {
                                            anchors.fill: parent
                                            visible: input.text === ""
                                            text: controller.typing === "link" ? Translation.tr("Paste the link of a playlist")
                                                : Translation.tr("Search music …")
                                            elide: Text.ElideRight
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: Appearance.colors.colOutline
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            enabled: controller.typing === ""
                                            cursorShape: Qt.IBeamCursor
                                            onClicked: controller.startSearch()
                                        }
                                    }
                                    StyledText {
                                        visible: text !== "" && controller.typing !== "link"
                                        text: controller.countText
                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                        font.features: ({ "tnum": 1 })
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }
                            Rectangle {
                                objectName: "sleepPill"
                                visible: controller.sleepLabel !== ""
                                implicitWidth: sleepRow.implicitWidth + 12
                                implicitHeight: 22
                                radius: Appearance.rounding.verysmall
                                color: ColorUtils.transparentize(Appearance.colors.colPrimary, sleepMouse.containsMouse ? 0.72 : 0.82)
                                border.width: 1
                                border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.5)
                                Row {
                                    id: sleepRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "bedtime"
                                        iconSize: 13
                                        fill: 1
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: controller.sleepLabel
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.features: ({ "tnum": 1 })
                                        color: Appearance.colors.colPrimary
                                    }
                                }
                                MouseArea {
                                    id: sleepMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: controller.cycleSleep()
                                }
                            }
                            StyledText {
                                visible: text !== ""
                                text: [controller.view === "playlists" || input.shown || !controller.countText || controller.countText === "0" ? "" : Translation.tr("%1 songs").arg(controller.countText), controller.sideText].filter(part => part).join("  ·  ")
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                font.features: ({ "tnum": 1 })
                                color: Appearance.colors.colSubtext
                            }
                            Row {
                                visible: controller.view === "local"
                                spacing: 2
                                Repeater {
                                    model: [["folder", Translation.tr("Folder")], ["artist", Translation.tr("Artist")], ["title", Translation.tr("Title")]]
                                    delegate: Rectangle {
                                        id: groupButton
                                        required property var modelData
                                        readonly property bool active: controller.groupBy === groupButton.modelData[0]
                                        objectName: "group-" + groupButton.modelData[0]
                                        implicitWidth: groupLabel.implicitWidth + 16
                                        implicitHeight: 24
                                        radius: Appearance.rounding.verysmall
                                        color: groupButton.active ? Appearance.colors.colMenuButton : groupMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                                        StyledText {
                                            id: groupLabel
                                            anchors.centerIn: parent
                                            text: groupButton.modelData[1]
                                            font.pixelSize: Appearance.font.pixelSize.smallie
                                            color: groupButton.active || groupMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                                        }
                                        MouseArea {
                                            id: groupMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: controller.setGroupBy(groupButton.modelData[0])
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 9

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colMenuSection

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 5
                                spacing: 5

                                StyledListView {
                                    id: list
                                    objectName: "musicList"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    clip: true
                                    spacing: 0
                                    animateAppearance: false
                                    animateRemove: false
                                    reuseItems: false
                                    model: controller.rows
                                    cacheBuffer: 200

                                    property real lastY: 0
                                    onContentYChanged: if (count > 0 && !settling) lastY = contentY
                                    property bool settling: false
                                    // A new list starts at the top again, so go back to where it was
                                    onModelChanged: Qt.callLater(() => list.reveal())
                                    function reveal(fresh) {
                                        if (count === 0)
                                            return;
                                        const smooth = animateScroll;
                                        animateScroll = false;
                                        settling = true;
                                        forceLayout();
                                        contentY = fresh ? 0 : Math.max(0, Math.min(lastY, contentHeight - height));
                                        const at = controller.selected;
                                        if (at >= 0) {
                                            if (at > 0 && controller.rows[at - 1]?.type === "header")
                                                positionViewAtIndex(at - 1, ListView.Contain);
                                            positionViewAtIndex(at, ListView.Contain);
                                        }
                                        settling = false;
                                        lastY = contentY;
                                        animateScroll = smooth;
                                    }

                                    delegate: Loader {
                                        id: item
                                        required property var modelData
                                        required property int index
                                        readonly property bool selected: item.index === controller.selected
                                        width: ListView.view.width
                                        sourceComponent: item.modelData.type === "track" ? trackRow : item.modelData.type === "header" ? headerRow : otherRow

                                        Component {
                                            id: trackRow
                                            MusicTrackRow {
                                                track: item.modelData.track
                                                query: controller.view === "search" ? controller.query : ""
                                                selected: item.selected
                                                focused: controller.listFocused
                                                playing: controller.view === "queue" ? item.modelData.track.uid === Music.currentUid : item.modelData.track.id === Music.current?.id
                                                played: controller.view === "queue" && item.index < Music.currentIndex
                                                showSource: controller.view === "queue" || controller.view === "playlist" || item.modelData.section === "lists" || (item.modelData.section === "net" && Boolean(track.copy || track.cached))
                                                actionIcon: controller.view === "queue" ? "close" : "playlist_add"
                                                onClicked: {
                                                    controller.select(item.index);
                                                    controller.stopTyping();
                                                    controller.activate(item.modelData, false);
                                                }
                                                onActionClicked: {
                                                    if (controller.view === "queue")
                                                        controller.removeRow(item.modelData);
                                                    else
                                                        controller.addToQueue(item.modelData);
                                                }
                                            }
                                        }
                                        Component {
                                            id: headerRow
                                            Item {
                                                implicitHeight: item.index > 0 ? 36 : 30
                                                SelectionHighlight {
                                                    visible: item.selected
                                                    focused: controller.listFocused
                                                }
                                                Row {
                                                    anchors {
                                                        left: parent.left
                                                        leftMargin: 9
                                                        right: parent.right
                                                        rightMargin: 10
                                                        verticalCenter: parent.verticalCenter
                                                        verticalCenterOffset: item.index > 0 && !item.selected ? 3 : 0
                                                    }
                                                    spacing: 10
                                                    MaterialSymbol {
                                                        width: 24
                                                        horizontalAlignment: Text.AlignHCenter
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: item.modelData.icon
                                                        iconSize: 17
                                                        color: Appearance.colors.colPrimary
                                                    }
                                                    StyledText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: Math.min(implicitWidth, 420)
                                                        text: item.modelData.name
                                                        textFormat: Text.PlainText
                                                        elide: Text.ElideRight
                                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                                        font.weight: Font.Bold
                                                        color: Appearance.colors.colPrimary
                                                    }
                                                    StyledText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: item.modelData.count
                                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                                        color: Appearance.colors.colSubtext
                                                    }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    enabled: Boolean(item.modelData.group)
                                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    onClicked: {
                                                        controller.select(item.index);
                                                        controller.activate(item.modelData, false);
                                                    }
                                                }
                                            }
                                        }
                                        Component {
                                            id: otherRow // A playlist or folder, something to do, or a remark
                                            Item {
                                                id: other
                                                readonly property var row: item.modelData
                                                implicitHeight: 34
                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: Appearance.rounding.verysmall
                                                    color: Appearance.colors.colLayer1Hover
                                                    visible: otherMouse.containsMouse && !item.selected
                                                }
                                                SelectionHighlight {
                                                    visible: item.selected
                                                    focused: controller.listFocused
                                                }
                                                RowLayout {
                                                    anchors {
                                                        fill: parent
                                                        leftMargin: 9
                                                        rightMargin: 10
                                                    }
                                                    spacing: 10
                                                    MusicCover {
                                                        visible: Boolean(other.row.cover)
                                                        track: other.row.cover ?? null
                                                        size: 24
                                                    }
                                                    MaterialSymbol {
                                                        visible: !other.row.cover
                                                        Layout.preferredWidth: 24
                                                        horizontalAlignment: Text.AlignHCenter
                                                        text: other.row.icon
                                                        iconSize: 19
                                                        color: other.row.type === "note" ? Appearance.colors.colSubtext : Appearance.colors.colPrimary
                                                    }
                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                                                        text: other.row.name
                                                        textFormat: Text.PlainText
                                                        elide: Text.ElideRight
                                                        color: other.row.type === "list" ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                                                    }
                                                    KeyHint {
                                                        visible: Boolean(other.row.hint)
                                                        key: other.row.hint ?? ""
                                                        keyColor: Appearance.colors.colPrimary
                                                    }
                                                    StyledText {
                                                        visible: Boolean(other.row.note)
                                                        text: other.row.note ?? ""
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                                        color: Appearance.colors.colSubtext
                                                    }
                                                    Item {
                                                        Layout.fillWidth: true
                                                        Layout.preferredWidth: 1
                                                    }
                                                    StyledText {
                                                        visible: other.row.type === "list"
                                                        text: (other.row.count === 1 ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(other.row.count ?? 0)) + "  " + Music.total(other.row.duration ?? 0)
                                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                                        color: Appearance.colors.colSubtext
                                                    }
                                                }
                                                MouseArea {
                                                    id: otherMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    enabled: other.row.type !== "note"
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        controller.select(item.index);
                                                        controller.activate(other.row, false);
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Column {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: -24
                                        visible: controller.view === "queue" && controller.rows.length === 0
                                        spacing: 8
                                        MaterialSymbol {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: "queue_music"
                                            iconSize: 44
                                            color: Appearance.colors.colOutline
                                        }
                                        StyledText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: Translation.tr("Nothing queued")
                                            font.pixelSize: Appearance.font.pixelSize.large
                                            color: Appearance.colors.colOnLayer0
                                        }
                                        Row {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            spacing: 20
                                            KeyHint { key: "/"; label: Translation.tr("Search"); keyColor: Appearance.colors.colPrimary }
                                            KeyHint { key: "p"; label: Translation.tr("Playlists"); keyColor: Appearance.colors.colPrimary }
                                            KeyHint { key: "f"; label: Translation.tr("Local"); keyColor: Appearance.colors.colPrimary }
                                        }
                                    }

                                    StyledText {
                                        anchors.centerIn: parent
                                        width: parent.width - 60
                                        visible: controller.rows.length === 0 && controller.view !== "queue"
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.Wrap
                                        color: Appearance.colors.colSubtext
                                        text: {
                                            switch (controller.view) {
                                            case "queue": return Translation.tr("The queue is empty. Songs you play or add with a show up here.");
                                            case "playlist": return Translation.tr("Reading the playlist …");
                                            case "local": return Music.scanning || !Music.connected ? Translation.tr("Reading your music …") : Music.songs > 0 ? "" : Translation.tr("No songs in your music folder");
                                            case "cached": return Translation.tr("Online songs you listen to are cached here (up to 1 GB) for instant offline playback.");
                                            case "search": return controller.query.trim() ? "" : Translation.tr("Your music, cached songs, and playlists show up while you type. Enter searches YouTube Music when empty (or Shift+Enter anytime).");
                                            }
                                            return "";
                                        }
                                    }
                                }

                                Rectangle { // What cannot work yet
                                    visible: Music.missing.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: missingText.implicitHeight + 16
                                    radius: Appearance.rounding.verysmall
                                    color: Appearance.colors.colMenuButton
                                    readonly property string install: "sudo pacman -S --needed " + Music.missing.join(" ")
                                    StyledText {
                                        id: missingText
                                        anchors {
                                            left: parent.left
                                            right: parent.right
                                            verticalCenter: parent.verticalCenter
                                            margins: 10
                                        }
                                        text: Translation.tr("Not installed yet. Click to copy:") + " " + parent.install
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                        color: Appearance.colors.colSubtext
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Quickshell.clipboardText = parent.install;
                                            controller.say(Translation.tr("Copied"));
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.preferredWidth: 318
                            Layout.maximumWidth: 318
                            Layout.fillHeight: true
                            spacing: 9

                            MusicNowPlaying {
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                id: upNext
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Appearance.rounding.small
                                color: Appearance.colors.colMenuSection
                                clip: true
                                readonly property var tracks: Music.entries.slice(Music.currentIndex + 1)

                                ColumnLayout {
                                    anchors {
                                        fill: parent
                                        margins: 5
                                    }
                                    spacing: 0
                                    Item {
                                        Layout.fillWidth: true
                                        implicitHeight: 30
                                        Row {
                                            anchors {
                                                left: parent.left
                                                leftMargin: 9
                                                verticalCenter: parent.verticalCenter
                                            }
                                            spacing: 10
                                            MaterialSymbol {
                                                width: 30
                                                horizontalAlignment: Text.AlignHCenter
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: controller.showLyrics ? "lyrics" : "queue_music"
                                                iconSize: 17
                                                color: Appearance.colors.colPrimary
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: controller.showLyrics ? Translation.tr("Lyrics") : Translation.tr("Up next")
                                                font.pixelSize: Appearance.font.pixelSize.smallie
                                                font.weight: Font.Bold
                                                color: Appearance.colors.colPrimary
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: !controller.showLyrics
                                                text: upNext.tracks.length || ""
                                                font.pixelSize: Appearance.font.pixelSize.smallie
                                                font.features: ({ "tnum": 1 })
                                                color: Appearance.colors.colSubtext
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (controller.showLyrics) {
                                                    controller.showLyrics = false;
                                                } else {
                                                    controller.show("queue");
                                                    controller.selectCurrent();
                                                }
                                            }
                                        }
                                        Row {
                                            anchors {
                                                right: parent.right
                                                rightMargin: 6
                                                verticalCenter: parent.verticalCenter
                                            }
                                            spacing: 5
                                            Rectangle {
                                                objectName: "radioModePill"
                                                visible: !controller.showLyrics && Music.current !== null
                                                implicitWidth: radioPillRow.implicitWidth + 12
                                                implicitHeight: 22
                                                radius: Appearance.rounding.verysmall
                                                color: Music.radioMode
                                                    ? ColorUtils.transparentize(Appearance.colors.colPrimary, radioPillMouse.containsMouse ? 0.72 : 0.80)
                                                    : (radioPillMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent")
                                                border.width: 1
                                                border.color: Music.radioMode
                                                    ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.55)
                                                    : ColorUtils.transparentize(Appearance.colors.colOutline, 0.75)

                                                Row {
                                                    id: radioPillRow
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    MaterialSymbol {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "auto_awesome"
                                                        iconSize: 13
                                                        fill: Music.radioMode ? 1 : 0
                                                        color: Music.radioMode ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                                    }
                                                    StyledText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: Music.radioLoading ? Translation.tr("Loading …") : Translation.tr("Autoplay")
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.Normal
                                                        color: Music.radioMode ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                                    }
                                                }
                                                MouseArea {
                                                    id: radioPillMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: Music.request("set_radio", { on: !Music.radioMode })
                                                }
                                            }
                                            Rectangle {
                                                objectName: "lyricsPill"
                                                visible: Music.current !== null
                                                implicitWidth: lyricsPillRow.implicitWidth + 10
                                                implicitHeight: 22
                                                radius: Appearance.rounding.verysmall
                                                color: controller.showLyrics
                                                    ? ColorUtils.transparentize(Appearance.colors.colPrimary, lyricsPillMouse.containsMouse ? 0.72 : 0.80)
                                                    : (lyricsPillMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent")
                                                border.width: 1
                                                border.color: controller.showLyrics
                                                    ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.55)
                                                    : ColorUtils.transparentize(Appearance.colors.colOutline, 0.75)
                                                Row {
                                                    id: lyricsPillRow
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    MaterialSymbol {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "lyrics"
                                                        iconSize: 13
                                                        fill: controller.showLyrics ? 1 : 0
                                                        color: controller.showLyrics ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                                    }
                                                    StyledText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "y"
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.Bold
                                                        color: controller.showLyrics ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                                    }
                                                }
                                                MouseArea {
                                                    id: lyricsPillMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: controller.toggleLyrics()
                                                }
                                            }
                                        }
                                    }
                                    Column {
                                        visible: !controller.showLyrics
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Repeater {
                                            model: upNext.tracks.slice(0, Math.max(0, Math.floor((upNext.height - 40) / 40)))
                                            delegate: MusicTrackRow {
                                                required property var modelData
                                                width: parent.width
                                                track: modelData
                                                tall: true
                                                showSource: Boolean(track.copy || track.cached)
                                                playing: false
                                                onClicked: Music.request("jump", { uid: modelData.uid })
                                            }
                                        }
                                    }
                                    Item {
                                        objectName: "lyricsPanel"
                                        visible: controller.showLyrics
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true

                                        Column {
                                            anchors.centerIn: parent
                                            width: parent.width - 28
                                            visible: !Music.lyricsEnabled && Music.current !== null
                                            spacing: 10
                                            StyledText {
                                                width: parent.width
                                                horizontalAlignment: Text.AlignHCenter
                                                wrapMode: Text.Wrap
                                                text: Translation.tr("Synced lyrics come from lrclib.net, which receives the song title and artist.")
                                                font.pixelSize: Appearance.font.pixelSize.smallie
                                                color: Appearance.colors.colSubtext
                                            }
                                            Rectangle {
                                                objectName: "enableLyricsButton"
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                implicitWidth: enableLyricsLabel.implicitWidth + 24
                                                implicitHeight: 30
                                                radius: Appearance.rounding.verysmall
                                                color: enableLyricsMouse.pressed ? Appearance.colors.colPrimaryActive : enableLyricsMouse.containsMouse ? Appearance.colors.colPrimaryHover : Appearance.colors.colPrimary
                                                StyledText {
                                                    id: enableLyricsLabel
                                                    anchors.centerIn: parent
                                                    text: Translation.tr("Enable lyrics")
                                                    font.pixelSize: Appearance.font.pixelSize.smallie
                                                    font.weight: Font.Bold
                                                    color: Appearance.colors.colOnPrimary
                                                }
                                                MouseArea {
                                                    id: enableLyricsMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: controller.enableLyrics()
                                                }
                                            }
                                        }

                                        ListView {
                                            id: lyricsList
                                            objectName: "lyricsList"
                                            anchors.fill: parent
                                            anchors.leftMargin: 9
                                            anchors.rightMargin: 9
                                            anchors.topMargin: 4
                                            anchors.bottomMargin: 4
                                            visible: Music.lyricsEnabled && controller.lyricsSynced.length > 0
                                            clip: true
                                            spacing: 6
                                            model: controller.lyricsSynced
                                            property int activeIndex: controller.activeLyricIndex
                                            onActiveIndexChanged: {
                                                if (activeIndex >= 0 && activeIndex < count)
                                                    positionViewAtIndex(activeIndex, ListView.Center);
                                            }
                                            delegate: Item {
                                                required property var modelData
                                                required property int index
                                                readonly property bool active: index === lyricsList.activeIndex
                                                width: lyricsList.width
                                                implicitHeight: lyricLine.implicitHeight + 4
                                                StyledText {
                                                    id: lyricLine
                                                    anchors {
                                                        left: parent.left
                                                        right: parent.right
                                                        verticalCenter: parent.verticalCenter
                                                    }
                                                    text: modelData.text || "♪"
                                                    textFormat: Text.PlainText
                                                    wrapMode: Text.Wrap
                                                    font.pixelSize: active ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.smallie
                                                    font.weight: active ? Font.Bold : Font.Normal
                                                    color: active ? Appearance.colors.colOnLayer0 : lyricMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                                                    opacity: active ? 1 : (index < lyricsList.activeIndex ? 0.55 : 0.8)
                                                }
                                                MouseArea {
                                                    id: lyricMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: Music.request("seek", { to: modelData.time })
                                                }
                                            }
                                        }

                                        Flickable {
                                            anchors.fill: parent
                                            anchors.margins: 9
                                            visible: Music.lyricsEnabled && controller.lyricsSynced.length === 0 && controller.lyricsPlain !== ""
                                            contentWidth: width
                                            contentHeight: plainLyricsText.implicitHeight
                                            clip: true
                                            StyledText {
                                                id: plainLyricsText
                                                width: parent.width
                                                text: controller.lyricsPlain
                                                textFormat: Text.PlainText
                                                wrapMode: Text.Wrap
                                                font.pixelSize: Appearance.font.pixelSize.smallie
                                                color: Appearance.colors.colSubtext
                                            }
                                        }

                                        StyledText {
                                            anchors.centerIn: parent
                                            width: parent.width - 28
                                            visible: Music.current === null || (Music.lyricsEnabled && controller.lyricsSynced.length === 0 && controller.lyricsPlain === "")
                                            horizontalAlignment: Text.AlignHCenter
                                            wrapMode: Text.Wrap
                                            text: Music.current === null ? Translation.tr("Nothing playing")
                                                : controller.lyricsLoading ? Translation.tr("Loading lyrics …")
                                                : controller.lyricsStatus === "instrumental" ? Translation.tr("Instrumental")
                                                : controller.lyricsStatus === "error" ? (controller.lyricsError || Translation.tr("Could not load lyrics"))
                                                : Translation.tr("No lyrics found")
                                            font.pixelSize: Appearance.font.pixelSize.smallie
                                            color: Appearance.colors.colOutline
                                        }
                                    }
                                }
                                StyledText {
                                    anchors.centerIn: parent
                                    visible: !controller.showLyrics && upNext.tracks.length === 0 && Music.current !== null
                                    text: Music.radioLoading ? Translation.tr("Loading recommendations …")
                                        : Music.repeat !== "off" && Music.current ? Translation.tr("Repeats from here") : Translation.tr("Nothing more")
                                    font.pixelSize: Appearance.font.pixelSize.smallie
                                    color: Appearance.colors.colOutline
                                }
                            }

                            Rectangle { // Music from somewhere else
                                objectName: "otherPlayer"
                                visible: controller.otherPlayer !== null
                                Layout.fillWidth: true
                                implicitHeight: 36
                                radius: Appearance.rounding.small
                                color: Appearance.colors.colMenuSection
                                RowLayout {
                                    anchors {
                                        fill: parent
                                        leftMargin: 14
                                        rightMargin: 12
                                    }
                                    spacing: 8
                                    MaterialSymbol {
                                        text: controller.otherPlayer?.isPlaying ? "pause" : "play_arrow"
                                        iconSize: 19
                                        fill: 1
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: [controller.otherPlayer?.identity, StringUtils.cleanMusicTitle(controller.otherPlayer?.trackTitle)].filter(part => part).join(": ")
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                        color: Appearance.colors.colSubtext
                                    }
                                    KeyHint {
                                        key: "o"
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: controller.otherPlayer?.togglePlaying()
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colMenuSection

                        RowLayout {
                            id: hintRow
                            visible: controller.notice === ""
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            readonly property var hints: controller.keyHints()
                            readonly property var always: ["Space", "b n", "s r", "Esc"]
                            spacing: 18
                            Repeater {
                                model: hintRow.hints.filter(hint => !hintRow.always.includes(hint[0]))
                                delegate: KeyHint {
                                    required property var modelData
                                    key: modelData[0]
                                    label: modelData[1]
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Repeater {
                                model: hintRow.hints.filter(hint => hintRow.always.includes(hint[0]))
                                delegate: KeyHint {
                                    required property var modelData
                                    key: modelData[0]
                                    label: modelData[1]
                                }
                            }
                        }
                        StyledText {
                            objectName: "musicNotice"
                            visible: controller.notice !== ""
                            anchors {
                                left: parent.left
                                right: parent.right
                                margins: 14
                                verticalCenter: parent.verticalCenter
                            }
                            text: controller.notice
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            color: Appearance.colors.colOnLayer0
                        }
                    }
                }
            }
        }
    }

    function open() {
        GlobalStates.musicPlayerScreen = null;
        if (GlobalStates.musicPlayerOpen)
            MenuFocus.raise(loader.item);
        GlobalStates.musicPlayerOpen = true;
    }

    function toggle() {
        if (GlobalStates.musicPlayerOpen) {
            if (MenuFocus.focusIfBackground(loader.item))
                return;
            GlobalStates.musicPlayerOpen = false;
        } else {
            root.open();
        }
    }

    IpcHandler {
        target: "musicPlayer"
        function toggle(): void { root.toggle(); }
        function open(): void { root.open(); }
        function close(): void { GlobalStates.musicPlayerOpen = false; }
    }

    GlobalShortcut {
        name: "musicPlayerToggle"
        description: "Toggles the music player"
        onPressed: root.toggle()
    }
    GlobalShortcut { // Super+M opened the media controls before; those are still there over IPC
        name: "mediaControlsToggle"
        description: "Toggles the music player"
        onPressed: root.toggle()
    }
}
