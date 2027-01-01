import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.verticalBar
import qs.modules.ii.sidebarRight
import "modules/ii/overlay/transit/transit.js" as Data

ShellRoot {
    id: root
    property int phase: 0
    property int ticks: 0
    property real planned: Date.now() + 8 * 60000
    property var station: ({ id: "A", name: "Durlacher Tor", key: "station:A", cardKey: "station:A" })
    PanelWindow {
        id: window
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "quickshell:now-playing-test"
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"

        VerticalBarContent { id: bar; width: 40; height: parent.height }
        SidebarRightContent { id: sidebar; anchors.right: parent.right; width: 460; height: 900 }
    }

    TestCase { id: driver; when: false; name: "NowPlayingTest" }
    function check(ok, message) {
        if (!ok) {
            console.error("FAIL: phase " + root.phase + " " + message);
            Qt.quit();
            throw new Error(message);
        }
    }
    function child(item, name) {
        return driver.qtest_results.findChild(item, name);
    }
    function trayKey(key) {
        sidebar.focusSection = "notifications";
        sidebar.handleShortcutKey({ key: key, modifiers: Qt.NoModifier, text: "" });
    }
    function event(line, delta, delay = 0) {
        const at = root.planned + delta * 60000;
        return {
            location: { type: "platform", parent: { type: "stop", id: "A", name: "Durlacher Tor" }, properties: { platformName: "2" } },
            transportation: { number: line, product: {class: 1}, destination: {name: "Spöck"}, properties: {RealtimeTripId: line} },
            departureTimePlanned: new Date(at).toISOString(),
            departureTimeEstimated: new Date(at + delay * 60000).toISOString(),
            infos: [{subtitle: "Platform works"}],
        };
    }
    function expectCommand(command) {
        const sent = Music.unsent.pop();
        check(sent && JSON.parse(sent).cmd === command, "expected " + command + ", got " + sent);
    }

    Process {
        id: fallback
        command: ["mpv", "--no-config", "--ao=null", "--no-video", "--no-terminal",
            "--script=/usr/lib/mpv-mpris/mpris.so", Quickshell.env("TEST_AUDIO") || ""]
    }
    Component.onCompleted: Config.blockWrites = true
    Timer {
        repeat: true
        running: true
        interval: 200
        onTriggered: {
            root.check(++root.ticks < 90, "timeout");
            if (!Persistent.ready || !Transit.favoritesLoaded)
                return;
            const timer = root.child(sidebar, "activeTimerNotification");
            const train = root.child(sidebar, "pinnedTrainNotification");
            const row = root.child(sidebar, "nowPlayingNotification");
            const ring = root.child(bar, "mediaRing");
            switch (root.phase) {
            case 0:
                if (!ring || !row || Notifications.list.length !== 1)
                    return;
                driver.parent = window.contentItem;
                root.check(!ring.visible && !row.visible, "idle");
                Persistent.states.sidebar.bottomGroup.collapsed = true;
                TimerService.startTimer(125);
                const stops = Data.parseDepartures({stopEvents: [root.event("S2", 0)]});
                Transit.togglePin(Data.boarding(stops[0], root.station));
                Music.covers.test = Quickshell.env("TEST_COVER");
                Music.entries = [{ uid: 3, id: "test", title: "Long title ".repeat(20), artist: "Artist ".repeat(20), source: "local", cover: true }];
                Music.currentUid = 3;
                Music.position = 30;
                Music.duration = 120;
                Music.playing = true;
                sidebar.resetTransientState();
                break;
            case 1:
                root.check(ring.visible && ring.icon === "pause" && ring.value === 0.25 && NowPlaying.playing, "playing ring");
                root.check(row.visible && row.y >= train.y + train.height && train.y >= timer.height, "live stack");
                root.check(NowPlaying.artwork.toString().endsWith("cover.svg"), "cached artwork");
                driver.mouseMove(ring, ring.width / 2, ring.height / 2);
                break;
            case 2:
                const card = root.child(bar, "mediaHoverCard");
                root.check(ring.parent.containsMouse && card?.parent && card.visible, "hover card");
                root.check(NowPlaying.accent.r > NowPlaying.accent.g, "red album accent");
                const hoverSeek = root.child(card, "nowPlayingSeek");
                driver.mouseClick(hoverSeek, hoverSeek.width / 2, hoverSeek.height / 2);
                const hoverSeekCmd = JSON.parse(Music.unsent.pop() || "{}");
                root.check(hoverSeekCmd.cmd === "seek" && Math.abs(hoverSeekCmd.to - 60) < 3, "hover seek: " + JSON.stringify(hoverSeekCmd));
                root.check(!GlobalStates.musicPlayerOpen, "hover seek does not open player");
                driver.mouseClick(card, card.width / 2, 125);
                root.expectCommand("toggle");
                driver.mouseClick(ring, ring.width / 2, ring.height / 2, Qt.LeftButton);
                root.expectCommand("toggle");
                Music.playing = false;
                break;
            case 3:
                root.check(!NowPlaying.playing && ring.visible && ring.icon === "play_arrow" && ring.value === 0.25 && row.visible, "paused");
                driver.mouseClick(ring, ring.width / 2, ring.height / 2, Qt.BackButton);
                root.expectCommand("previous");
                driver.mouseClick(ring, ring.width / 2, ring.height / 2, Qt.ForwardButton);
                root.expectCommand("next");
                driver.mouseClick(ring, ring.width / 2, ring.height / 2, Qt.RightButton);
                root.check(GlobalStates.musicPlayerOpen, "bar right-click opens player");
                driver.mouseClick(ring, ring.width / 2, ring.height / 2, Qt.RightButton);
                root.check(!GlobalStates.musicPlayerOpen, "bar right-click closes player");
                root.check(timer.selected, "timer first");
                root.trayKey(Qt.Key_J);
                root.check(train.selected, "train second");
                root.trayKey(Qt.Key_J);
                root.check(row.selected, "music third");
                const traySeek = root.child(row, "nowPlayingSeek");
                driver.mouseClick(traySeek, traySeek.width * 0.75, traySeek.height / 2);
                const traySeekCmd = JSON.parse(Music.unsent.pop() || "{}");
                root.check(traySeekCmd.cmd === "seek" && Math.abs(traySeekCmd.to - 90) < 4, "tray seek: " + JSON.stringify(traySeekCmd));
                root.check(!GlobalStates.musicPlayerOpen, "tray seek does not open player");
                root.trayKey(Qt.Key_J);
                root.check(!row.selected && !timer.selected && !train.selected, "notifications fourth");
                root.trayKey(Qt.Key_K);
                root.check(row.selected, "back to music");
                root.trayKey(Qt.Key_Space);
                root.expectCommand("toggle");
                root.trayKey(Qt.Key_B);
                root.expectCommand("previous");
                root.trayKey(Qt.Key_N);
                root.expectCommand("next");
                root.trayKey(Qt.Key_X);
                root.check(Notifications.list.length === 1, "x does not delete history from music");
                Notifications.discardAllNotifications();
                break;
            case 4:
                root.check(!Notifications.list.length && row.visible && row.selected, "clear excludes music");
                root.trayKey(Qt.Key_Return);
                break;
            case 5:
                root.check(GlobalStates.musicPlayerOpen && !GlobalStates.sidebarRightOpen, "Enter opens player");
                GlobalStates.musicPlayerOpen = false;
                driver.mouseClick(row, 30, 30);
                root.phase = 50;
                return;
            case 50:
                root.check(GlobalStates.musicPlayerOpen, "card opens player");
                root.phase = 5;
                Music.currentUid = -1;
                break;
            case 6:
                root.check(!ring.visible && !row.visible && timer.visible && train.visible, "idle restores tray");
                if (Quickshell.env("TEST_AUDIO")) {
                    fallback.running = true;
                    break;
                }
                root.phase = 9;
                return;
            case 7:
                if (!NowPlaying.playing)
                    return;
                root.check(ring.visible && row.visible && !!NowPlaying.player, "MPRIS fallback");
                driver.mouseClick(ring, ring.width / 2, ring.height / 2);
                break;
            case 8:
                if (NowPlaying.playing)
                    return;
                root.check(row.visible && ring.visible, "MPRIS pause");
                fallback.running = false;
                break;
            case 9:
                if (row.visible || ring.visible)
                    return;
                console.log("PASS: bar, hover, clicks, live stack, keyboard, idle, MPRIS", !!Quickshell.env("TEST_AUDIO"));
                Qt.quit();
                return;
            }
            root.phase++;
        }
    }
}
