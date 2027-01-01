import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.musicPlayer

ShellRoot {
    id: root
    property int step: 0
    property int ticks: 0
    property int waited: 0
    property var controller: null

    MusicPlayer { id: player }
    PanelWindow { // Another menu, to take the keyboard
        id: other
        visible: false
        implicitWidth: 200
        implicitHeight: 100
        anchors { top: true; right: true }
        WlrLayershell.namespace: "quickshell:test-other"
        WlrLayershell.layer: MenuFocus.layer(other)
        WlrLayershell.keyboardFocus: MenuFocus.keyboardFocus(other)
        onVisibleChanged: MenuFocus.track(other, visible)
        Item { anchors.fill: parent; focus: true }
    }
    TestCase { id: driver; when: false; name: "MusicPlayer" }

    function check(value, message) {
        if (!value) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }
    function same(value, expected, message) {
        check(JSON.stringify(value) === JSON.stringify(expected), message + ": " + JSON.stringify(value) + " instead of " + JSON.stringify(expected));
    }
    function find(name, parent) { // Also what a Repeater has made
        for (const child of (parent ?? controller).children) {
            const found = child.objectName === name ? child : find(name, child);
            if (found)
                return found;
        }
        return null;
    }
    function press(key, modifiers) { driver.keyClick(key, modifiers ?? Qt.NoModifier); }
    function type(text) {
        for (const letter of text)
            driver.keyClick(letter);
    }
    function click(name) {
        const item = find(name);
        check(item && item.visible, name + " is there to click");
        driver.mouseClick(item, item.width / 2, item.height / 2);
    }
    function names(type) { return controller.rows.filter(row => row.type === (type ?? "track")).map(row => row.track?.title ?? row.name); }
    function selectedName() { return controller.row?.track?.title ?? controller.row?.name; }
    function queue() { return Music.entries.map(entry => entry.title); }

    // Each step waits until its condition holds, then does something
    readonly property var steps: [
        [() => true, () => player.open()],
        [() => {
            controller = driver.qtest_results.findChild(player, "musicController");
            return controller?.activeFocus && controller.view === "local" && names().length === 4;
        }, () => {
            driver.parent = controller;
            same([controller.width, controller.height], [878, 864], "size of the window");
            check(find("musicList").width > 500 && find("musicSlider").width > 150, "the list is on the left and the song on the right");
            same(names("header"), ["Ferry", "Garden"], "folders");
            same(names(), ["Anchor", "Night Ferry", "Night Garden", "Overgrown"], "songs by folder");
            // Folding, and moving over the headers
            press("j"); press("j");
            same(selectedName(), "Night Ferry", "j");
            press("k");
            same(selectedName(), "Anchor", "k");
            press("h");
            same([names(), selectedName()], [["Night Garden", "Overgrown"], "Ferry"], "h folds the group");
            press("l");
            press(Qt.Key_Tab);
            same(selectedName(), "Garden", "Tab goes to the next section");
            press("G", Qt.ShiftModifier);
            same(selectedName(), "Overgrown", "G goes to the bottom");
            press("g");
            same(selectedName(), "Ferry", "g goes to the top");
            press("v");
        }],
        [() => controller.groupBy === "artist" && names("header").length === 2, () => {
            same(names("header"), ["Ida", "Tarn"], "v groups by artist");
            click("group-title");
        }],
        [() => names().length === 4, () => {
            same(names("header"), [], "a click on Title lists all songs");
            press("/");
            same([controller.view, controller.typing], ["search", "search"], "/ opens search");
            check(find("musicInput").activeFocus, "typing goes to the search");
            type("night");
        }],
        [() => controller.found.local.length === 2, () => {
            same([controller.query, names()], ["night", ["Night Ferry", "Night Garden"]], "results while typing");
            same(names("action"), ["Search YouTube Music for “night”"], "YouTube Music action shown");
            same(selectedName(), "Night Ferry", "the best result is selected");
            press(Qt.Key_Return);
            check(controller.typing === "" && controller.activeFocus && controller.askedOnline === "", "Enter goes to the results, offline");
            press("j");
            same(selectedName(), "Night Garden", "j moves in the results");
            press("a");
        }],
        [() => queue().length === 1, () => {
            check(!Music.playing, "adding does not start the music");
            press("/");
            same([controller.query, controller.typing], ["night", "search"], "/ keeps the words for editing");
            same(controller.askedOnline, "", "YouTube is not asked while typing");
            press(Qt.Key_Return, Qt.ShiftModifier);
            same(controller.askedOnline, "night", "Shift+Enter asks YouTube Music");
        }],
        [() => controller.foundOnline.length === 2, () => {
            same(names("header"), ["Your music", "YouTube Music"], "sections");
            same(selectedName(), "Night Ferry", "the first new song is selected");
            check(controller.row.section === "net" && controller.row.track.copy, "its file is known");
            press("j");
            press(Qt.Key_Return);
        }],
        [() => Music.playing && Music.current?.title === "Night Online", () => {
            same(queue(), ["Night Garden", "Night Online"], "it plays after the current song");
            same(find("musicTitle").text, "Night Online", "the record shows it");
            press(Qt.Key_Tab);
        }],
        [() => Music.radioMode && queue().length === 4, () => {
            same(queue(), ["Night Garden", "Night Online", "Radio One", "Radio Two"], "Tab in search switches to YouTube autoplay queue");
            // Selecting another song while Autoplay is active must play it via play_radio (regression check)
            press("k");
            press(Qt.Key_Return);
        }],
        [() => Music.playing && Music.current?.title === "Night Ferry" && queue().length === 6, () => {
            same(queue(), ["Night Garden", "Night Online", "Night Ferry", "Night Online", "Radio One", "Radio Two"], "Enter switches song with Autoplay active");
            press(Qt.Key_Tab);
        }],
        [() => !Music.radioMode && queue().length === 3, () => {
            same(queue(), ["Night Garden", "Night Online", "Night Ferry"], "Tab again restores normal queue");
            // Volume, sleep timer, lyrics opt-in, and like
            press("-");
        }],
        [() => Music.volume === 95, () => {
            press("=");
        }],
        [() => Music.volume === 100, () => {
            press("z");
        }],
        [() => Music.sleepMode === "15m", () => {
            check(find("sleepPill")?.visible, "sleep pill shown in header");
            press("z"); press("z"); press("z"); press("z");
        }],
        [() => Music.sleepMode === "", () => {
            press("y");
            check(controller.showLyrics && find("lyricsPanel")?.visible, "y toggles lyrics panel");
            check(find("enableLyricsButton")?.visible, "opt-in button shown before enabling lyrics");
            press("y");
            check(!controller.showLyrics, "y closes lyrics panel");
            press("e");
        }],
        [() => Music.liked.count === 1, () => {
            press(Qt.Key_Space);
        }],
        [() => !Music.playing, () => {
            press(Qt.Key_Escape);
            same(controller.view, "local", "Esc goes back to where the search began");
            press("p");
            press("t");
            same(controller.typing, "link", "t asks for a link");
            find("musicInput").text = "https://music.youtube.com/playlist?list=PLabcdefghijk";
            press(Qt.Key_Return);
        }],
        [() => Music.playlists.length === 1 && controller.typing === "" && selectedName() === "Late Drive", () => {
            same(names("list"), ["Liked", "Late Drive", "Ferry", "Garden"], "liked, playlists and folders");
            press(Qt.Key_Return);
        }],
        [() => controller.view === "playlist" && names().length === 3, () => {
            press("j");
            press(Qt.Key_Return);
        }],
        [() => Music.playing && Music.current?.title === "Night Radio", () => {
            same(queue(), ["Night Ferry", "Night Radio", "Copper"], "the playlist is the queue");
            // Shift+A starts autoplay from any track row with a video id
            press("A", Qt.ShiftModifier);
        }],
        [() => Music.radioMode && Music.current?.title === "Night Radio" && queue().length >= 3, () => {
            press(Qt.Key_Return);
        }],
        [() => !Music.radioMode && queue().length === 3 && Music.current?.title === "Night Radio", () => {
            press("s");
            press("r");
        }],
        [() => Music.shuffle && Music.repeat === "all", () => {
            press("s");
            press("r");
            press("r");
        }],
        [() => !Music.shuffle && Music.repeat === "off", () => press("n")],
        [() => Music.current?.title === "Copper", () => press("b")],
        [() => Music.current?.title === "Night Radio", () => press(".")],
        [() => Music.position === 5, () => press(",")],
        [() => Music.position === 0, () => {
            press("q");
            same([controller.view, selectedName()], ["queue", "Night Radio"], "q shows the queue at the current song");
            press(Qt.Key_J, Qt.ShiftModifier);
        }],
        [() => queue()[2] === "Night Radio", () => {
            same(selectedName(), "Night Radio", "the selection moves along");
            press("k");
            press("x");
        }],
        [() => queue().length === 2, () => {
            same(queue(), ["Night Ferry", "Night Radio"], "x removes");
            press("u");
        }],
        [() => queue().length === 3, () => {
            // The header with the mouse
            click("searchPill");
            check(controller.view === "search" && controller.typing === "search", "a click on Search");
            type("radio?");
            same(find("musicInput").text, "radio?", "? is a letter inside the words");
            press(Qt.Key_Escape);
            same(controller.view, "queue", "Esc goes back to the queue");
            click("pill-playlists");
            same(controller.view, "playlists", "a click on Playlists");
            click("pill-local");
            same(controller.view, "local", "a click on Local");
        }],
        [() => controller.view === "local", () => {
            click("pill-cached");
            same(controller.view, "cached", "a click on Cached");
            press("/");
            type("radio");
        }],
        [() => controller.found.playlists.length === 1, () => {
            same([names(), names("header")], [["Night Radio"], ["In your playlists"]], "songs of saved playlists are found offline");
            press(Qt.Key_Down);
            press(Qt.Key_Return);
        }],
        [() => queue().length === 4, () => {
            // Another menu takes the keyboard and gives it back
            press(Qt.Key_Escape);
            other.visible = true;
        }],
        [() => MenuFocus.top === other && !controller.activeFocus, () => {
            player.toggle();
            check(GlobalStates.musicPlayerOpen, "the key for the player raises it from the background");
        }],
        [() => controller.activeFocus && MenuFocus.top !== other, () => {
            other.visible = false;
            press(Qt.Key_Escape);
            check(!GlobalStates.musicPlayerOpen, "Esc closes it");
        }],
        [() => MenuFocus.stack.length === 0, () => player.open()],
        [() => controller.activeFocus, () => {
            check(Music.playing && queue().length === 4, "the music went on");
            GlobalFocusGrab.dismiss();
            check(!GlobalStates.musicPlayerOpen, "it closes with the other menus");
            player.open();
        }],
        [() => controller.activeFocus, () => {
            press("q");
            press(Qt.Key_X, Qt.ShiftModifier);
        }],
        [() => queue().length < 4, () => press(Qt.Key_X, Qt.ShiftModifier)],
        [() => queue().length === 0 && !Music.playing, () => {
            console.log("PASS: music player");
            Qt.quit();
        }]
    ]

    Component.onCompleted: Config.blockWrites = true
    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            const [ready, act] = root.steps[root.step];
            if (!ready()) {
                root.waited++;
                root.check(root.waited < 160, "step " + root.step + " waited too long: " + root.controller?.view + " " + JSON.stringify(root.queue()) + " " + root.controller?.notice + " " + act);
                return;
            }
            root.waited = 0;
            root.step++;
            act();
        }
    }
}
