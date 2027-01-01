import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.overlay
import qs.modules.ii.verticalBar
import qs.modules.ii.sidebarRight
import "modules/ii/overlay/transit/transit.js" as Data

ShellRoot {
    id: root
    property int phase: 0
    property int ticks: 0
    property real planned: Date.now() + 8 * 60000
    property var station: ({ id: "A", name: "Durlacher Tor", key: "station:A", cardKey: "station:A" })
    property var route: ({ id: "A", name: "Durlacher Tor", key: "route:A>B", cardKey: "route:B>A" })
    property var rows: []
    property var frame
    property real centerY

    PanelWindow {
        id: window
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "quickshell:transit-test"
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"

        OverlayContent { id: overlay; anchors.fill: parent }
        VerticalBarContent { id: bar; width: 40; height: parent.height }
        SidebarRightContent { id: sidebar; anchors.right: parent.right; width: 460; height: 900 }
    }

    TestCase { id: driver; when: false; name: "TransitPin" }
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
    function press(key) {
        driver.keyClick(key);
    }
    function trayKey(key) {
        sidebar.focusSection = "notifications";
        sidebar.handleShortcutKey({ key: key, modifiers: Qt.NoModifier, text: "" });
    }
    function shot(item, name) {
        const path = Quickshell.env("TRANSIT_SCREENSHOTS");
        if (path)
            item.grabToImage(result => result.saveToFile(path + "/" + name + ".png"));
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
    function reply(key, events, generation = Transit.pinGeneration) {
        const route = key.startsWith("route:");
        Transit.current = {key: key, kind: route ? "trips" : "departures", generation: generation};
        Transit.finish(JSON.stringify(route ? {journeys: events} : {stopEvents: events}), false);
    }
    function seed() {
        Transit.setResult(station.key, {items: root.rows, updated: Date.now(), error: "", loading: false});
    }
    function stateChecks() {
        root.rows = Data.parseDepartures({stopEvents: [event("4", -3), event("S2", 0), event("S11", 5)]});
        seed();
        const pin = Data.boarding(root.rows[1], station);
        Transit.togglePin(pin);
        check(Transit.watchedKeys.join() === station.key && Transit.interval(station.key) === 30000, "watch one pin at half interval");
        const generation = Transit.pinGeneration;
        Transit.togglePin(Data.boarding(root.rows[0], station));
        reply(station.key, [event("4", -3, 10)], generation);
        check(Transit.pinnedDeparture.line === "4" && !Transit.pinnedDeparture.delay, "old reply ignored on replacement");
        Transit.togglePin(pin);
        reply(station.key, [event("S2", 0, 3)]);
        check(Transit.pinnedDeparture.delay === 3 && Transit.statusText(Transit.pinnedDeparture) === "+3 min", "delay follows event");
        const cancelled = event("S2", 0);
        cancelled.isCancelled = true;
        reply(station.key, [cancelled]);
        check(Transit.pinnedDeparture.cancelled, "cancellation");
        reply(station.key, [event("S2", 0)]);
        check(!Transit.pinnedDeparture.cancelled && !Transit.pinnedDeparture.delay, "recovery");
        Transit.now = planned + 29999;
        check(Transit.pinnedDeparture && Data.minutesLeft(Transit.pinnedDeparture, Transit.now) === 0, "grace and Now");
        Transit.now = planned + 30000;
        check(!Transit.pinnedDeparture && !Transit.watchedKeys.length, "30 second expiry stops watch");
        Transit.now = Date.now();
        Transit.togglePin(Data.boarding(root.rows[1], route));
        reply(route.key, []);
        check(Transit.pinnedDeparture.stale && Transit.watchedKeys.join() === station.key, "fallback to station");
        reply(station.key, [event("S2", 0, 4)]);
        check(!Transit.pinnedDeparture.stale && Transit.pinnedDeparture.delay === 4, "station recovers pin");
        Transit.clearPin();
        seed();
    }

    Component.onCompleted: Config.blockWrites = true
    Timer {
        repeat: true
        running: true
        interval: 180
        onTriggered: {
            root.check(++root.ticks < 110, "timeout");
            if (!Persistent.ready || !Transit.favoritesLoaded)
                return;
            const widget = OverlayContext.widget("departures");
            const timer = root.child(sidebar, "activeTimerNotification");
            const train = root.child(sidebar, "pinnedTrainNotification");
            const indicator = root.child(bar, "pinnedTransit");
            const ws = root.child(bar, "barWorkspaces");
            switch (root.phase) {
            case 0:
                if (Notifications.list.length !== 1)
                    return;
                TimerService.resetTimer();
                root.stateChecks();
                Transit.addStation(root.station);
                Persistent.states.sidebar.bottomGroup.collapsed = true;
                Persistent.states.overlay.departures.tab = 1;
                Persistent.states.overlay.departures.width = 440;
                Persistent.states.overlay.departures.height = 380;
                Persistent.states.overlay.departures.x = 200;
                Persistent.states.overlay.open = ["departures"];
                GlobalStates.overlayOpen = true;
                break;
            case 1:
                if (!widget || !widget.keyboardFocused || !indicator || !train || !ws)
                    return;
                root.check(!timer.visible && !train.visible && !indicator.visible, "initially no live cards");
                driver.parent = window.contentItem;
                root.centerY = ws.mapToItem(bar,0,0).y;
                root.frame = [widget.x,widget.y,widget.width,widget.height];
                root.press(Qt.Key_D);
                root.press(Qt.Key_Space);
                root.check(widget.deleteArmed && !widget.picking, "delete confirmation blocks picker");
                root.press(Qt.Key_Escape);
                root.press(Qt.Key_Slash);
                widget.setSearch("Durlacher");
                root.press(Qt.Key_Space);
                root.press(Qt.Key_T);
                root.check(!widget.picking && Transit.searchText === "Durlacher t", "input keeps spaces: " + Transit.searchText);
                root.press(Qt.Key_Escape);
                root.press(Qt.Key_Return);
                root.check(widget.expandedKey === root.station.key, "Enter still opens details");
                root.press(Qt.Key_Space);
                break;
            case 2:
                root.check(widget.picking && widget.picker.entries.length === 3, "Space opens picker");
                root.check(root.frame.join() === [widget.x,widget.y,widget.width,widget.height].join(), "fixed geometry");
                root.press(Qt.Key_J);
                root.check(widget.picker.selected.line === "S2", "j selects S2");
                root.press(Qt.Key_K);
                root.check(widget.picker.selected.line === "4", "k moves up");
                root.press(Qt.Key_Return);
                root.press(Qt.Key_J);
                root.press(Qt.Key_Return);
                root.check(Transit.pinnedDeparture.line === "S2", "Enter replaces train");
                root.press(Qt.Key_Return);
                root.check(!Transit.pinnedDeparture, "Enter again clears pin");
                driver.mouseClick(root.child(widget.picker, "trainList").itemAtIndex(1), 85, 16);
                break;
            case 3:
                root.shot(widget, "picker");
                root.shot(indicator, "indicator");
                root.phase = 30;
                return;
            case 30:
                root.phase = 3;
                root.check(Transit.pinnedDeparture?.line === "S2", "row click pins");
                root.check(indicator.visible && indicator.width === 36 && !indicator.showStatusIcon && !indicator.showDelay,
                    "top-section bar indicator without pin icon " + [indicator.visible, indicator.width, indicator.height]);
                root.check(ws.mapToItem(bar,0,0).y === root.centerY && indicator.mapToItem(bar,0,indicator.height).y < root.centerY, "workspaces stay centered below top indicator");
                root.check(train.visible && !timer.visible && train.height === 77, "train alone");
                root.press(Qt.Key_Space);
                root.check(!widget.picking && widget.expandedKey === root.station.key, "Space returns to details");
                break;
            case 4:
                root.shot(widget, "collapsed");
                root.phase = 40;
                return;
            case 40:
                root.phase = 4;
                driver.mouseClick(root.child(root.child(widget, "stationList").itemAtIndex(0), "expandDepartures0"), 10, 10);
                root.check(widget.picking && widget.picker.selected.line === "S2", "expand icon selects pin");
                root.press(Qt.Key_Escape);
                root.check(!widget.picking && GlobalStates.overlayOpen, "Esc exits picker first");
                root.press(Qt.Key_Escape);
                Persistent.states.overlay.open = [];
                TimerService.startTimer(125);
                sidebar.resetTransientState();
                break;
            case 5:
                root.check(!widget && !GlobalStates.overlayOpen && !Transit.widgetActive && Transit.watchedKeys.join() === root.station.key, "closed overlay keeps watch");
                root.check(timer.visible && timer.selected && train.visible && train.y >= timer.height + 6, "timer above train");
                root.trayKey(Qt.Key_J);
                root.check(train.selected && !timer.selected, "j selects train");
                root.trayKey(Qt.Key_J);
                root.check(!train.selected && !timer.selected, "j reaches notification");
                root.trayKey(Qt.Key_K);
                root.check(train.selected, "k returns to train");
                root.trayKey(Qt.Key_K);
                root.check(timer.selected, "k returns to timer");
                root.trayKey(Qt.Key_J);
                root.shot(sidebar, "tray");
                root.trayKey(Qt.Key_Space);
                break;
            case 6:
                root.check(GlobalStates.overlayOpen && widget?.picking && widget.picker.selected.line === "S2", "tray Space reopens unloaded widget");
                root.press(Qt.Key_R);
                break;
            case 7:
                if (Transit.current || Transit.queue.length || !Transit.results[root.station.key]?.error)
                    return;
                root.check(Transit.pinnedDeparture.stale && Transit.statusText(Transit.pinnedDeparture) === "Last known", "manual refresh failure");
                root.reply(root.station.key,[root.event("S2",0,4)]);
                root.check(!Transit.pinnedDeparture.stale, "recovered");
                GlobalStates.overlayOpen = false;
                driver.mouseMove(indicator, 15, 15);
                break;
            case 8:
                root.shot(indicator.ticket, "popup");
                root.phase = 80;
                return;
            case 80:
                root.phase = 8;
                root.check(indicator.containsMouse && indicator.ticketVisible && indicator.ticket.departure.delay === 4
                    && indicator.ticket.notice === "Platform works" && indicator.ticket.width > 350, "hover shows real delayed ticket with notice");
                driver.mouseClick(indicator, 15, 15);
                break;
            case 9:
                root.check(GlobalStates.overlayOpen && widget.picking && widget.picker.selected.line === "S2", "bar click opens pin");
                const pin = Transit.pinnedDeparture;
                root.trayKey(Qt.Key_X);
                root.check(!Transit.pinnedDeparture && TimerService.timerRunning && Notifications.list.length === 1, "x only clears train");
                Transit.togglePin(pin);
                root.trayKey(Qt.Key_K);
                root.check(train.selected, "reselect train");
                root.trayKey(Qt.Key_Return);
                root.check(!Transit.pinnedDeparture, "Enter clears train");
                Transit.togglePin(pin);
                TimerService.resetTimer();
                Notifications.discardAllNotifications();
                break;
            case 10:
                root.check(train.visible && !timer.visible && !Notifications.list.length && !!Transit.pinnedDeparture, "Clear All excludes train");
                GlobalStates.overlayOpen = false;
                driver.mouseClick(train, 35, 40);
                break;
            case 11:
                root.check(GlobalStates.overlayOpen && widget.picking, "tray click opens pin");
                driver.mouseClick(root.child(sidebar,"unpinDeparture"), 12, 12);
                root.check(!Transit.pinnedDeparture, "close button unpins");
                console.log("PASS: transit service, picker, timer/train/list navigation, bar geometry and ticket hover");
                Qt.quit();
                return;
            }
            root.phase++;
        }
    }
}
