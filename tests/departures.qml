import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.overlay
import qs.modules.ii.verticalBar

// Driven by test_departures_ui.py against fake_efa.py: adds a route and a station by stop search,
// stars the route, swaps it, sets a walking time, removes the station; the bar shows the route.
ShellRoot {
    id: root
    property int phase: 0
    property string routeKey: ""

    PanelWindow {
        id: window
        screen: Quickshell.screens[0]
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:departures-test"
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        OverlayContent {
            id: content
            anchors.fill: parent
        }
        Rectangle { // The bar's indicator, on a bar-like background
            x: 20
            y: 300
            width: indicator.implicitWidth + 8
            height: indicator.implicitHeight + 8
            radius: 8
            color: Appearance.colors.colLayer1
            VerticalTransit {
                id: indicator
                anchors.centerIn: parent
            }
        }
    }

    function check(value, message) {
        if (!value) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }
    function key(code, modifiers = Qt.NoModifier) {
        const event = { key: code, modifiers: modifiers, text: "", accepted: true, isAutoRepeat: false };
        content.handleKey(event);
        return event.accepted;
    }
    readonly property var widget: OverlayContext.widget("departures")
    function shot(name) {
        content.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + `/departures-${name}.png`));
    }

    Component.onCompleted: {
        Config.options.transit.efaUrl = Quickshell.env("TEST_EFA_URL");
        Persistent.states.overlay.open = ["departures"];
        Persistent.states.overlay.departures.x = 600;
        Persistent.states.overlay.departures.y = 120;
        Persistent.states.overlay.departures.height = 640;
        GlobalStates.overlayOpen = true;
    }

    Timer {
        running: true
        interval: 700
        repeat: true
        onTriggered: {
            const w = root.widget;
            if (root.phase === 0) {
                if (!w || !Transit.favoritesLoaded || Config.options.transit.efaUrl.indexOf("127.0.0.1") < 0)
                    return;
                root.check(w.items.length === 0 && w.routesTab, "no routes at first");
                root.key(Qt.Key_Slash);
                root.check(w.adding === "from", "/ asks where from");
                w.setSearch("Hauptbahnhof");
                root.phase = 1;
            } else if (root.phase === 1) { // Stop search answers
                if (Transit.searchResults.length === 0)
                    return;
                w.pick(Transit.searchResults[0]);
                root.check(w.adding === "to" && w.addFrom.id === Transit.searchResults[0].id, "then where to");
                root.check(w.closeBlocker !== "", "it does not close with a number while adding");
                w.setSearch("Durlach");
                root.phase = 2;
            } else if (root.phase === 2) {
                if (Transit.searchResults.length < 2 || Transit.searching)
                    return;
                w.pick(Transit.searchResults.find(stop => stop.id !== w.addFrom.id));
                root.check(w.adding === "" && Transit.routes.length === 1, "the route is added");
                root.routeKey = Transit.routes[0].key;
                root.check(!Transit.routes[0].favorite, "not starred yet");
                root.check(!indicator.visible, "the bar stays hidden without a pinned train");
                root.phase = 3;
            } else if (root.phase === 3) { // Its connections arrive
                const result = Transit.results[root.routeKey];
                if (!result || result.items.length === 0)
                    return;
                root.check(result.items[0].lines.length > 0 && result.items[0].arrival > result.items[0].departure, "connections are read");
                root.key(Qt.Key_F);
                root.check(Transit.routes[0].favorite, "f stars it");
                root.check(!indicator.visible, "starring alone does not show in the bar");
                root.key(Qt.Key_W);
                root.key(Qt.Key_W);
                root.check(Transit.routes[0].walk === 2, "w adds walking time");
                root.key(Qt.Key_Return);
                root.check(w.expandedKey === root.routeKey, "Enter shows the details");
                root.shot("route");
                root.phase = 31;
            } else if (root.phase === 31) {
                root.key(Qt.Key_S);
                root.check(Transit.extraKeys.length === 1 && Transit.extraKeys[0] !== root.routeKey, "s asks for the other way round");
                root.phase = 4;
            } else if (root.phase === 4) {
                if (!(Transit.results[Transit.extraKeys[0]]?.updated > 0))
                    return;
                root.key(Qt.Key_Space);
                const first = w.picker.selected;
                root.check(first && first.source.key === Transit.extraKeys[0], "picker uses reversed route");
                root.key(Qt.Key_Return);
                root.check(Transit.pinnedDeparture?.line === first.line && Transit.pinnedDeparture.planned === first.planned,
                    "pin uses first ride, independent of walk time");
                root.check(indicator.visible, "pin shows in the bar");
                root.key(Qt.Key_Space);
                root.key(Qt.Key_S);
                root.check(Transit.extraKeys.length === 0 && Transit.watchedKeys.includes(first.source.key), "pin keeps reversed query");
                Transit.openPinnedDeparture();
                root.phase = 41;
            } else if (root.phase === 41) {
                root.check(w.picking && w.picker.source.key === Transit.pinnedDeparture.source.key && Transit.isPinned(w.picker.selected),
                    "reopening the pin restores reversed direction and selected train");
                root.key(Qt.Key_Return);
                root.key(Qt.Key_Escape);
                root.check(!Transit.pinnedDeparture && !indicator.visible && Transit.routes[0].walk === 2, "unpinning hides bar indicator and preserves walking time");
                root.key(Qt.Key_S);
                root.check(Transit.extraKeys.length === 0, "s again goes back");
                // Stations
                root.key(Qt.Key_L);
                root.check(!w.routesTab && w.items.length === 0, "l: the stations");
                root.key(Qt.Key_Slash);
                root.check(w.adding === "station", "/ adds a station there");
                w.setSearch("Karlsruhe");
                root.phase = 5;
            } else if (root.phase === 5) {
                if (Transit.searchResults.length === 0 || Transit.searching)
                    return;
                w.pick(Transit.searchResults[0]);
                root.check(Transit.stations.length === 1 && w.adding === "", "the station is added");
                root.phase = 6;
            } else if (root.phase === 6) {
                const result = Transit.results[Transit.stations[0].key];
                if (!result || result.items.length === 0)
                    return;
                root.check(result.items.some(departure => departure.notices.length > 0), "notices are read");
                root.shot("station");
                root.phase = 7;
            } else if (root.phase === 7) {
                root.key(Qt.Key_D);
                root.check(w.deleteArmed && w.closeBlocker !== "", "d arms removing");
                root.key(Qt.Key_Escape);
                root.check(!w.deleteArmed && GlobalStates.overlayOpen && Transit.stations.length === 1, "Esc cancels");
                root.key(Qt.Key_D);
                root.key(Qt.Key_D);
                root.check(Transit.stations.length === 0, "d d removes it");
                root.key(Qt.Key_H);
                root.check(w.routesTab, "h: back to the routes");
                root.phase = 8;
            } else {
                console.log("PASS: departures widget (stop search, route, star, walk, swap, details, station, remove, bar)");
                Qt.quit();
            }
        }
    }

    Timer {
        running: true
        interval: 40000
        onTriggered: root.check(false, "timed out in phase " + root.phase)
    }
}
