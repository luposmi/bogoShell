pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.ii.overlay
import QtQuick
import Quickshell
import Quickshell.Io
import "../modules/ii/overlay/transit/transit.js" as TransitData

/**
 * Connections and departures from the KVV journey planner (EFA) for the departures widget and the
 * bar. Routes (start -> stop) and stations added in the widget last until the shell restarts;
 * favorites are kept on this computer (state directory, transit.json). Results are fetched one
 * request at a time while the widget or a pinned departure needs them.
 */
Singleton {
    id: root

    readonly property string baseUrl: Config.options.transit.efaUrl.replace(/\/+$/, "")
    readonly property string favoritesPath: `${Directories.state}/transit.json`

    // { key, from: { id, name }, to: { id, name }, walk (minutes), favorite }
    property list<var> routes: []
    // { key, id, name, favorite }
    property list<var> stations: []
    property bool favoritesLoaded: false

    // key -> { items, updated (ms), error, loading }
    property var results: ({})
    property bool widgetActive: false // The widget is shown: refresh everything it lists
    property list<string> extraKeys: [] // More keys the widget shows (routes the other way round)

    // One session-only boarding event. source.key is the actual query (possibly reversed),
    // source.cardKey identifies the saved card, and watchKey can fall back to the stop board.
    property var pinnedDeparture: null
    property int pinGeneration: 0
    property bool openPinPending: false

    function isPinned(event) {
        return TransitData.sameDeparture(root.pinnedDeparture, event);
    }
    function clearPin() {
        root.pinGeneration++;
        root.openPinPending = false;
        root.pinnedDeparture = null;
    }
    function togglePin(event) {
        if (root.isPinned(event)) {
            root.clearPin();
        } else if (event?.stopId && event.planned != null && !event.cancelled && TransitData.departureTime(event) > Date.now()) {
            root.pinGeneration++;
            root.pinnedDeparture = Object.assign({}, event, {
                watchKey: event.source.key, stale: !!root.results[event.source.key]?.error,
            });
        }
    }
    function expirePin() {
        if (root.pinnedDeparture && root.now >= TransitData.departureTime(root.pinnedDeparture) + 30000)
            root.clearPin();
    }
    function openPinnedDeparture() {
        if (!root.pinnedDeparture)
            return;
        const overlay = Persistent.states.overlay;
        if (!overlay.open.includes("departures"))
            overlay.open = [...overlay.open, "departures"];
        OverlayContext.focusedWidget = "departures";
        GlobalStates.overlayOpen = true;
        // The overlay loader can instantiate Departures after this call.
        root.openPinPending = true;
    }

    function timeText(event) {
        const planned = TransitData.clock(event.planned);
        return event.delay ? planned + " → " + TransitData.clock(event.estimated) : planned;
    }
    function statusText(event) {
        if (event.cancelled)
            return Translation.tr("Cancelled");
        if (event.stale)
            return Translation.tr("Last known");
        if (event.delay)
            return Translation.tr("%1 min").arg((event.delay > 0 ? "+" : "") + event.delay);
        return event.estimated == null ? Translation.tr("Scheduled") : Translation.tr("On time");
    }
    function statusColor(event) {
        if (event.cancelled || event.stale)
            return Appearance.colors.colError;
        if (TransitData.departureTime(event) - root.now <= 120000)
            return Appearance.colors.colTertiary;
        return event.delay > 0 ? Appearance.colors.colError : Appearance.colors.colPrimary;
    }
    function stopText(event) {
        return event.stopName + (event.platform ? "  ·  " + Translation.tr("Platform %1").arg(event.platform) : "");
    }

    readonly property list<string> watchedKeys: {
        const keys = root.widgetActive ? [...root.routes.map(route => route.key), ...root.stations.map(station => station.key), ...root.extraKeys] : [];
        const watch = root.pinnedDeparture?.watchKey;
        if (watch && !keys.includes(watch))
            keys.push(watch);
        return Array.from(new Set(keys));
    }
    onWatchedKeysChanged: Qt.callLater(root.poll)

    // Adding and removing; only favorites are written to disk
    function addRoute(from, to) {
        const key = TransitData.routeKey(from.id, to.id);
        if (!root.routes.some(route => route.key === key))
            root.routes = [...root.routes, { key: key, from: from, to: to, walk: 0, favorite: false }];
        return key;
    }
    function addStation(stop) {
        const key = TransitData.stationKey(stop.id);
        if (!root.stations.some(station => station.key === key))
            root.stations = [...root.stations, { key: key, id: stop.id, name: stop.name, favorite: false }];
        return key;
    }
    function remove(key) {
        const wasFavorite = root.find(key)?.favorite;
        root.routes = root.routes.filter(route => route.key !== key);
        root.stations = root.stations.filter(station => station.key !== key);
        if (wasFavorite)
            root.writeFavorites();
    }
    function find(key) {
        return root.routes.find(route => route.key === key) ?? root.stations.find(station => station.key === key) ?? null;
    }
    function update(key, changes) {
        const change = item => item.key === key ? Object.assign({}, item, changes) : item;
        root.routes = root.routes.map(change);
        root.stations = root.stations.map(change);
        if (root.find(key)?.favorite || changes.favorite === false)
            root.writeFavorites();
    }
    function toggleFavorite(key) {
        const item = root.find(key);
        if (item)
            root.update(key, { favorite: !item.favorite });
    }
    function setWalk(key, minutes) {
        root.update(key, { walk: Math.max(0, Math.min(60, minutes)) });
    }
    function moveItem(key, step) {
        const shift = list => {
            const index = list.findIndex(item => item.key === key);
            const target = index + step;
            if (index < 0 || target < 0 || target >= list.length)
                return list;
            const result = list.slice();
            result.splice(target, 0, result.splice(index, 1)[0]);
            return result;
        };
        root.routes = shift(root.routes);
        root.stations = shift(root.stations);
        if (root.find(key)?.favorite)
            root.writeFavorites();
    }

    function writeFavorites() {
        const data = {
            routes: root.routes.filter(route => route.favorite).map(route => ({ from: route.from, to: route.to, walk: route.walk })),
            stations: root.stations.filter(station => station.favorite).map(station => ({ id: station.id, name: station.name })),
        };
        favoritesFile.setText(JSON.stringify(data, null, 2));
    }
    FileView {
        id: favoritesFile
        path: root.favoritesPath
        printErrors: false // Missing until something is saved
        onLoaded: {
            let data = {};
            try {
                data = JSON.parse(favoritesFile.text() || "{}") ?? {};
            } catch (e) {
                console.warn("[Transit] Cannot read the favorites:", e);
            }
            const routes = (data.routes ?? []).filter(route => route?.from?.id && route?.to?.id).map(route => ({
                key: TransitData.routeKey(route.from.id, route.to.id), from: route.from, to: route.to, walk: route.walk ?? 0, favorite: true,
            }));
            const stations = (data.stations ?? []).filter(station => station?.id).map(station => ({
                key: TransitData.stationKey(station.id), id: station.id, name: station.name ?? station.id, favorite: true,
            }));
            // Favorites first, then what was added before they were read
            root.routes = [...routes, ...root.routes.filter(route => !routes.some(other => other.key === route.key))];
            root.stations = [...stations, ...root.stations.filter(station => !stations.some(other => other.key === station.key))];
            root.favoritesLoaded = true;
        }
        onLoadFailed: root.favoritesLoaded = true // No favorites yet
    }

    // Stop search for adding routes and stations
    property string searchText: ""
    property list<var> searchResults: []
    property bool searching: false
    onSearchTextChanged: searchDelay.restart()
    Timer {
        id: searchDelay
        interval: 300
        onTriggered: {
            if (root.searchText.trim().length < 2) {
                root.searchResults = [];
                return;
            }
            root.enqueue({ kind: "stops", key: "search", url: TransitData.stopsUrl(root.baseUrl, root.searchText.trim()) });
        }
    }

    // Requests
    function requestFor(key) {
        if (key.startsWith("route:")) {
            const [from, to] = key.slice("route:".length).split(">");
            return { kind: "trips", key: key, url: TransitData.tripsUrl(root.baseUrl, from, to, 5) };
        }
        if (key.startsWith("station:"))
            return { kind: "departures", key: key, url: TransitData.departuresUrl(root.baseUrl, key.slice("station:".length), 14) };
        return null;
    }
    function refresh(key) {
        const request = root.requestFor(key);
        if (request)
            root.enqueue(request);
    }
    function refreshAll() {
        for (const key of root.watchedKeys)
            root.refresh(key);
    }

    property list<var> queue: []
    property var current: null
    function enqueue(request) {
        if (root.current?.key === request.key && request.key !== "search")
            return;
        root.queue = [...root.queue.filter(other => other.key !== request.key), request];
        if (request.key !== "search")
            root.setResult(request.key, { loading: true });
        Qt.callLater(root.next);
    }
    function next() {
        if (root.current || root.queue.length === 0)
            return;
        root.current = Object.assign({}, root.queue[0], { generation: root.pinGeneration });
        root.queue = root.queue.slice(1);
        if (root.current.key === "search")
            root.searching = true;
        fetcher.command = ["curl", "-sS", "--fail", "--max-time", "12", "-A", "bogoShell", root.current.url];
        fetcher.running = true;
    }
    function setResult(key, changes) {
        const results = Object.assign({}, root.results);
        results[key] = Object.assign({ items: [], updated: 0, error: "", loading: false }, results[key] ?? {}, changes);
        root.results = results;
    }
    function finish(text, failed) {
        const request = root.current;
        root.current = null;
        if (!request)
            return;
        if (request.key === "search") {
            root.searching = false;
            try {
                root.searchResults = failed ? [] : TransitData.parseStops(JSON.parse(text));
            } catch (e) {
                root.searchResults = [];
            }
        } else {
            let items = null;
            try {
                if (!failed) {
                    const data = JSON.parse(text);
                    items = request.kind === "trips" ? TransitData.parseTrips(data) : TransitData.parseDepartures(data);
                }
            } catch (e) {
                items = null;
            }
            if (request.key === root.pinnedDeparture?.watchKey && request.generation === root.pinGeneration) {
                root.pinnedDeparture = TransitData.updatePin(root.pinnedDeparture, items);
                root.expirePin();
            }
            if (items)
                root.setResult(request.key, { items: items, updated: Date.now(), error: "", loading: false });
            else
                root.setResult(request.key, { error: Translation.tr("No answer from the journey planner"), loading: false, updated: root.results[request.key]?.updated ?? 0, failedAt: Date.now() });
        }
        Qt.callLater(root.next);
    }
    Process {
        id: fetcher
        stdout: StdioCollector {
            id: fetched
        }
        onExited: (exitCode, exitStatus) => root.finish(fetched.text, exitCode !== 0)
    }

    // Refresh what is watched once it is older than refreshSeconds (half while something leaves soon)
    function interval(key) {
        const items = root.results[key]?.items ?? [];
        const now = Date.now();
        const pinSoon = root.pinnedDeparture?.watchKey === key && TransitData.departureTime(root.pinnedDeparture) - now <= 600000;
        const soon = pinSoon || items.some(item => {
            const leaves = item.departure ?? item.estimated ?? item.planned;
            return leaves > now && leaves - now < 10 * 60000;
        });
        return Config.options.transit.refreshSeconds * 1000 / (soon ? 2 : 1);
    }
    function poll() {
        const now = Date.now();
        for (const key of root.watchedKeys) {
            const result = root.results[key];
            if (result?.loading || root.queue.some(request => request.key === key) || root.current?.key === key)
                continue;
            const last = Math.max(result?.updated ?? 0, result?.failedAt ?? 0);
            if (now - last >= root.interval(key))
                root.refresh(key);
        }
    }
    Timer {
        running: root.watchedKeys.length > 0
        interval: 5000
        repeat: true
        onTriggered: root.poll()
    }

    // The clock for "in N min": once a second while something is shown, the bar's every 15 s is enough
    property real now: Date.now()
    onNowChanged: root.expirePin()
    Timer {
        running: root.watchedKeys.length > 0
        interval: root.widgetActive || (root.pinnedDeparture && TransitData.departureTime(root.pinnedDeparture) - root.now <= 600000) ? 1000 : 15000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }
}
