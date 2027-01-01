pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.overlay
import "transit.js" as TransitData

/**
 * Trains and trams from the KVV journey planner: the next connections of saved routes (start ->
 * stop) and the departures of saved stations. Added routes and stations last until the shell
 * restarts; starred ones (f) are kept on this computer. The first starred route shows in the bar.
 */
StyledOverlayWidget {
    id: root
    minimumWidth: 440
    minimumHeight: 380

    readonly property int tab: Persistent.states.overlay.departures.tab // 0 connections, 1 stations
    readonly property bool routesTab: root.tab === 0
    readonly property list<var> items: root.routesTab ? Transit.routes : Transit.stations
    property string selectedKey: ""
    readonly property int selectedIndex: Math.max(0, root.items.findIndex(item => item.key === root.selectedKey))
    readonly property var selected: root.items[root.selectedIndex] ?? null
    property string expandedKey: ""
    readonly property alias picker: trainPicker
    readonly property bool picking: !!trainPicker.source
    property bool deleteArmed: false
    property var swapped: ({}) // route key -> shown the other way round (until the shell restarts)

    // Adding: "station", or "from" then "to" for a route
    property string adding: ""
    property var addFrom: null
    property int searchIndex: 0

    closeBlocker: root.deleteArmed ? Translation.tr("Confirm or cancel removing first")
        : root.adding ? Translation.tr("Finish or cancel adding first (Esc)") : ""

    // What a route card shows: its stops, maybe swapped, and the key of those results
    function view(route) {
        if (!route.from)
            return { key: route.key, from: null, to: null };
        const swap = !!root.swapped[route.key];
        const from = swap ? route.to : route.from;
        const to = swap ? route.from : route.to;
        return { key: TransitData.routeKey(from.id, to.id), from: from, to: to };
    }

    function sourceFor(item) {
        const shown = root.view(item);
        const stop = shown.from ?? item;
        return { key: shown.key, cardKey: item.key, id: stop.id, name: stop.name };
    }
    function openPin() {
        if (!Transit.openPinPending || !Transit.pinnedDeparture || !GlobalStates.overlayOpen)
            return;
        Transit.openPinPending = false;
        const source = Transit.pinnedDeparture.source;
        if (root.adding)
            root.stopAdding();
        root.setTab(source.cardKey.startsWith("route:") ? 0 : 1);
        if (root.routesTab)
            root.swapped = Object.assign({}, root.swapped, { [source.cardKey]: source.key !== source.cardKey });
        root.selectedKey = source.cardKey;
        trainPicker.show(source);
        OverlayContext.requestKeyFocus();
        MenuFocus.focusIfBackground(root.QsWindow.window);
    }
    Component.onCompleted: Qt.callLater(root.openPin)
    Connections {
        target: Transit
        function onOpenPinPendingChanged() {
            if (Transit.openPinPending)
                Qt.callLater(root.openPin);
        }
    }

    Binding {
        target: Transit
        property: "widgetActive"
        value: root.visible && GlobalStates.overlayOpen
    }
    Binding {
        target: Transit
        property: "extraKeys"
        value: {
            const keys = Transit.routes.filter(route => root.swapped[route.key]).map(route => root.view(route).key);
            if (root.picking && !Transit.find(trainPicker.source.cardKey))
                keys.push(trainPicker.source.key);
            return keys;
        }
    }

    function select(index) {
        if (root.items.length === 0)
            return;
        const clamped = Math.max(0, Math.min(index, root.items.length - 1));
        root.selectedKey = root.items[clamped].key;
        root.deleteArmed = false;
        list.positionViewAtIndex(clamped, ListView.Contain);
    }
    function setTab(tab) {
        Persistent.states.overlay.departures.tab = tab;
        root.deleteArmed = false;
        root.expandedKey = "";
        root.selectedKey = "";
    }
    onItemsChanged: if (!root.items.some(item => item.key === root.selectedKey)) root.selectedKey = root.items[0]?.key ?? ""

    function startAdding() {
        root.deleteArmed = false;
        root.adding = root.routesTab ? "from" : "station";
        root.addFrom = null;
        searchInput.text = "";
        Transit.searchText = "";
        root.searchIndex = 0;
        searchInput.forceActiveFocus();
    }
    function setSearch(text) { // For tests
        searchInput.text = text;
    }
    function stopAdding() {
        root.adding = "";
        root.addFrom = null;
        searchInput.text = "";
        Transit.searchText = "";
        OverlayContext.requestKeyFocus();
    }
    function pick(stop) {
        if (!stop)
            return;
        if (root.adding === "station") {
            root.selectedKey = Transit.addStation(stop);
            root.stopAdding();
        } else if (root.adding === "from") {
            root.addFrom = stop;
            root.adding = "to";
            searchInput.text = "";
            Transit.searchText = "";
            root.searchIndex = 0;
        } else if (root.adding === "to") {
            if (stop.id === root.addFrom.id)
                return;
            root.selectedKey = Transit.addRoute(root.addFrom, stop);
            root.stopAdding();
        }
    }
    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            root.deleteArmed = false;
            if (!GlobalStates.overlayOpen)
                trainPicker.source = null;
            if (!GlobalStates.overlayOpen && root.adding)
                root.stopAdding();
        }
    }

    keyHints: root.picking ? [
        { keys: ["j", "k"], label: Translation.tr("Train") },
        { keys: ["↵"], label: Transit.isPinned(trainPicker.selected) ? Translation.tr("Unpin")
            : Transit.pinnedDeparture ? Translation.tr("Replace pin")
            : root.routesTab ? Translation.tr("Pin first train") : Translation.tr("Pin train") },
        { keys: ["Space"], label: Translation.tr("Back") },
        { keys: ["r"], label: Translation.tr("Refresh") },
    ] : root.adding ? [
        { keys: ["↑", "↓"], label: Translation.tr("Select") },
        { keys: ["↵"], label: Translation.tr("Pick") },
        { keys: ["Esc"], label: Translation.tr("Cancel") },
    ] : root.deleteArmed ? [
        { keys: ["d"], label: Translation.tr("Confirm removing") },
        { keys: ["Esc"], label: Translation.tr("Cancel") },
    ] : [
        { keys: ["h", "l"], label: Translation.tr("Tab") },
        { keys: ["j", "k"], label: Translation.tr("Select") },
        { keys: ["Space"], label: Translation.tr("Expand") },
        { keys: ["/"], label: root.routesTab ? Translation.tr("Add route") : Translation.tr("Add station") },
        { keys: ["f"], label: Translation.tr("Keep (star)") },
        { keys: ["↵"], label: Translation.tr("Details") },
        ...(root.routesTab ? [{ keys: ["s"], label: Translation.tr("Other way") }, { keys: ["w", "W"], label: Translation.tr("Walk ±1 min") }] : []),
        { keys: ["d", "d"], label: Translation.tr("Remove") },
        { keys: ["J", "K"], label: Translation.tr("Reorder") },
        { keys: ["r"], label: Translation.tr("Refresh") },
    ]

    onKeyPressed: event => {
        if (root.adding || (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            return;
        const shift = event.modifiers & Qt.ShiftModifier;
        const item = root.selected;
        if (root.picking) {
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Space) {
                if (!event.isAutoRepeat)
                    trainPicker.back();
            } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                trainPicker.select(trainPicker.cursor + 1);
            } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                trainPicker.select(trainPicker.cursor - 1);
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (!event.isAutoRepeat)
                    Transit.togglePin(trainPicker.selected);
            } else if (event.key === Qt.Key_R) {
                trainPicker.refresh();
            } else {
                return;
            }
        } else if (root.deleteArmed && event.key === Qt.Key_Escape) {
            root.deleteArmed = false;
        } else if (event.key === Qt.Key_Space && !shift && item && !root.deleteArmed) {
            if (!event.isAutoRepeat)
                trainPicker.show(root.sourceFor(item));
        } else if (event.key === Qt.Key_D && !shift && item) {
            if (root.deleteArmed) {
                root.deleteArmed = false;
                Transit.remove(item.key);
            } else {
                root.deleteArmed = true;
            }
        } else if (event.key === Qt.Key_H || event.key === Qt.Key_L) {
            root.setTab(root.routesTab ? 1 : 0);
        } else if (event.key === Qt.Key_J && shift && item) {
            Transit.moveItem(item.key, 1);
            Qt.callLater(() => root.select(root.selectedIndex));
        } else if (event.key === Qt.Key_K && shift && item) {
            Transit.moveItem(item.key, -1);
            Qt.callLater(() => root.select(root.selectedIndex));
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
            root.select(root.selectedIndex + 1);
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            root.select(root.selectedIndex - 1);
        } else if (event.key === Qt.Key_Slash) {
            root.startAdding();
        } else if (event.key === Qt.Key_F && item) {
            Transit.toggleFavorite(item.key);
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && item) {
            root.expandedKey = root.expandedKey === item.key ? "" : item.key;
        } else if (event.key === Qt.Key_S && !shift && item && root.routesTab) {
            const swapped = Object.assign({}, root.swapped);
            swapped[item.key] = !swapped[item.key];
            root.swapped = swapped;
            Transit.refresh(root.view(item).key);
        } else if (event.key === Qt.Key_W && item && root.routesTab) {
            Transit.setWalk(item.key, item.walk + (shift ? -1 : 1));
        } else if (event.key === Qt.Key_R) {
            if (shift)
                Transit.refreshAll();
            else if (item)
                Transit.refresh(root.routesTab ? root.view(item).key : item.key);
        } else {
            return;
        }
        event.accepted = true;
    }

    function delayText(delay) {
        return delay === null || delay === undefined ? "" : delay > 0 ? `+${delay}` : delay < 0 ? `${delay}` : "";
    }
    function updatedText(result) {
        if (!result)
            return "";
        if (result.error)
            return result.error;
        if (!result.updated)
            return result.loading ? Translation.tr("Loading…") : "";
        const seconds = Math.round((Transit.now - result.updated) / 1000);
        return seconds < 60 ? Translation.tr("now") : Translation.tr("%1 min ago").arg(Math.floor(seconds / 60));
    }

    contentItem: OverlayBackground {
        radius: root.contentRadius
        property real padding: 6
        ColumnLayout {
            anchors {
                fill: parent
                margins: parent.padding
            }
            spacing: 6

            DeparturePicker {
                id: trainPicker
                visible: root.picking
                focused: root.keyboardFocused
                Layout.fillWidth: true
                Layout.fillHeight: true
                onBack: {
                    trainPicker.source = null;
                    Qt.callLater(() => list.positionViewAtIndex(root.selectedIndex, ListView.Contain));
                }
            }

            SecondaryTabBar {
                id: tabBar
                visible: !root.picking
                Layout.fillWidth: true
                currentIndex: root.tab
                onCurrentIndexChanged: if (currentIndex !== root.tab) root.setTab(currentIndex)
                SecondaryTabButton {
                    buttonIcon: "route"
                    buttonText: Translation.tr("Connections")
                }
                SecondaryTabButton {
                    buttonIcon: "departure_board"
                    buttonText: Translation.tr("Stations")
                }
            }

            ColumnLayout { // Adding: search a stop
                Layout.fillWidth: true
                visible: root.adding !== ""
                spacing: 4
                StyledText {
                    Layout.leftMargin: 4
                    text: root.adding === "station" ? Translation.tr("Add a station")
                        : root.adding === "from" ? Translation.tr("New route: where from?")
                        : Translation.tr("New route from %1: where to?").arg(root.addFrom?.name ?? "")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Appearance.rounding.verysmall
                    color: Appearance.colors.colMenuChromeOverlay
                    border.width: 1
                    border.color: Appearance.colors.colPrimary
                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: 8
                            rightMargin: 8
                        }
                        MaterialSymbol {
                            text: "search"
                            iconSize: 18
                            color: Appearance.colors.colSubtext
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: searchInput.text.length === 0
                                text: Translation.tr("Stop name, e.g. Durlach Bahnhof")
                                color: Appearance.colors.colSubtext
                                font.pixelSize: Appearance.font.pixelSize.smaller
                            }
                            StyledTextInput {
                                id: searchInput
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                clip: true
                                onTextChanged: {
                                    Transit.searchText = text;
                                    root.searchIndex = 0;
                                }
                                Keys.onPressed: event => {
                                    const results = Transit.searchResults;
                                    if (event.key === Qt.Key_Escape) {
                                        root.stopAdding();
                                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        root.pick(results[root.searchIndex]);
                                    } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier))) {
                                        root.searchIndex = Math.min(root.searchIndex + 1, Math.max(0, results.length - 1));
                                    } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier))) {
                                        root.searchIndex = Math.max(root.searchIndex - 1, 0);
                                    } else {
                                        return;
                                    }
                                    event.accepted = true;
                                }
                            }
                        }
                        StyledText {
                            visible: Transit.searching
                            text: "…"
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
                Repeater {
                    model: root.adding ? Transit.searchResults : []
                    delegate: RippleButton {
                        id: result
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        implicitHeight: 30
                        buttonRadius: Appearance.rounding.verysmall
                        readonly property bool isSelected: index === root.searchIndex
                        colBackground: "transparent"
                        onClicked: root.pick(modelData)
                        SelectionHighlight {
                            visible: result.isSelected
                            focused: root.keyboardFocused
                        }
                        contentItem: StyledText {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: result.modelData.name
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }
            }

            ListView {
                id: list
                objectName: "stationList"
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.picking && root.adding === ""
                clip: true
                spacing: 6
                model: root.items
                delegate: Rectangle {
                    id: card
                    required property var modelData
                    required property int index
                    readonly property bool isSelected: modelData.key === root.selected?.key
                    readonly property bool expanded: root.expandedKey === modelData.key
                    readonly property var shown: root.routesTab ? root.view(modelData) : null
                    readonly property string resultKey: root.routesTab ? shown.key : modelData.key
                    readonly property var source: root.sourceFor(modelData)
                    readonly property var result: Transit.results[resultKey] ?? null
                    readonly property list<var> entries: {
                        const items = card.result?.items ?? [];
                        if (!root.routesTab)
                            return items.filter(item => (item.estimated ?? item.planned) > Transit.now - 30000).slice(0, card.expanded ? 12 : 5);
                        return TransitData.reachable(items, Transit.now, modelData.walk).slice(0, card.expanded ? 5 : 3);
                    }
                    readonly property list<var> notices: {
                        const all = [];
                        for (const entry of card.entries) {
                            for (const notice of entry.notices ?? []) {
                                if (!all.some(other => other.title === notice.title))
                                    all.push(notice);
                            }
                        }
                        return all;
                    }
                    width: ListView.view.width
                    implicitHeight: cardColumn.implicitHeight + 16
                    radius: Appearance.rounding.verysmall
                    color: card.isSelected ? "transparent" : Appearance.colors.colMenuChromeOverlay

                    SelectionHighlight {
                        visible: card.isSelected
                        focused: root.keyboardFocused
                        accent: root.deleteArmed ? Appearance.colors.colError : Appearance.colors.colPrimary
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            root.select(card.index);
                            root.expandedKey = root.expandedKey === card.modelData.key ? "" : card.modelData.key;
                        }
                    }

                    ColumnLayout {
                        id: cardColumn
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: 8
                        }
                        spacing: 4

                        RowLayout { // Header: star, name, walking time, state
                            Layout.fillWidth: true
                            spacing: 6
                            MaterialSymbol {
                                text: "star"
                                fill: card.modelData.favorite ? 1 : 0
                                iconSize: 18
                                color: card.modelData.favorite ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: Transit.toggleFavorite(card.modelData.key)
                                }
                            }
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: root.deleteArmed && card.isSelected ? Translation.tr("d again: remove")
                                    : root.routesTab ? `${card.shown.from.name}  →  ${card.shown.to.name}` : card.modelData.name
                                font.weight: Font.Bold
                                color: root.deleteArmed && card.isSelected ? Appearance.colors.colError : Appearance.colors.colOnLayer1
                            }
                            Row {
                                visible: root.routesTab && card.modelData.walk > 0
                                spacing: 2
                                MaterialSymbol {
                                    text: "directions_walk"
                                    iconSize: 16
                                    color: Appearance.colors.colSubtext
                                }
                                StyledText {
                                    text: `${card.modelData.walk} min`
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                }
                            }
                            StyledText {
                                text: root.updatedText(card.result)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: card.result?.error ? Appearance.colors.colError : Appearance.colors.colSubtext
                            }
                            RippleButton {
                                objectName: "expandDepartures" + card.index
                                focusPolicy: Qt.NoFocus
                                implicitWidth: 26
                                implicitHeight: 24
                                enabled: !root.deleteArmed
                                onClicked: {
                                    OverlayContext.focusedWidget = root.identifier;
                                    OverlayContext.requestKeyFocus();
                                    root.select(card.index);
                                    trainPicker.show(card.source);
                                }
                                contentItem: MaterialSymbol {
                                    text: "open_in_full"
                                    iconSize: 17
                                    horizontalAlignment: Text.AlignHCenter
                                }
                                StyledToolTip { text: Translation.tr("Expand (Space)") }
                            }
                        }

                        StyledText {
                            visible: !card.modelData.favorite && card.isSelected
                            text: Translation.tr("Until the shell restarts: f keeps it")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }

                        StyledText {
                            visible: card.entries.length === 0 && (card.result?.updated ?? 0) > 0
                            text: root.routesTab ? Translation.tr("No connections found") : Translation.tr("No departures")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }

                        Repeater { // Connections
                            model: root.routesTab ? card.entries : []
                            delegate: ColumnLayout {
                                id: trip
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    TimeText {
                                        planned: trip.modelData.departurePlanned
                                        delay: trip.modelData.delay
                                        cancelled: trip.modelData.cancelled
                                    }
                                    Row {
                                        spacing: 3
                                        Repeater {
                                            model: trip.modelData.lines
                                            delegate: LineChip {
                                                required property var modelData
                                                line: modelData.line
                                                mode: modelData.mode
                                            }
                                        }
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: `${Math.round((trip.modelData.arrival - trip.modelData.departure) / 60000)} min · ${Translation.tr("arr")} ${TransitData.clock(trip.modelData.arrival)}`
                                            + (trip.modelData.platform ? ` · ${Translation.tr("Pl.")} ${trip.modelData.platform}` : "")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: trip.modelData.platformChanged ? Appearance.colors.colError : Appearance.colors.colSubtext
                                    }
                                    StyledText {
                                        readonly property real leave: trip.modelData.departure - card.modelData.walk * 60000
                                        text: trip.modelData.cancelled ? Translation.tr("cancelled")
                                            : card.modelData.walk > 0 ? Translation.tr("leave %1").arg(TransitData.until(leave, Transit.now))
                                            : TransitData.until(trip.modelData.departure, Transit.now)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: trip.modelData.cancelled ? Appearance.colors.colError : Appearance.colors.colOnLayer1
                                    }
                                    MaterialSymbol {
                                        visible: !!Transit.pinnedDeparture && Transit.isPinned(TransitData.boarding(trip.modelData, card.source))
                                        text: "keep"
                                        fill: 1
                                        iconSize: 16
                                        color: Appearance.colors.colPrimary
                                    }
                                }
                                Repeater { // Details: every leg
                                    model: card.expanded ? trip.modelData.legs : []
                                    delegate: StyledText {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 12
                                        elide: Text.ElideRight
                                        text: modelData.walk
                                            ? Translation.tr("walk %1 min to %2").arg(modelData.duration).arg(modelData.to)
                                            : `${TransitData.clock(modelData.departure)} ${modelData.line} ${Translation.tr("from")} ${modelData.from}`
                                                + (modelData.fromPlatform ? ` (${Translation.tr("Pl.")} ${modelData.fromPlatform})` : "")
                                                + ` → ${modelData.to} ${TransitData.clock(modelData.arrival)}`
                                                + (modelData.toPlatform ? ` (${Translation.tr("Pl.")} ${modelData.toPlatform})` : "")
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: modelData.cancelled ? Appearance.colors.colError : Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }

                        Repeater { // Departures
                            model: root.routesTab ? [] : card.entries
                            delegate: RowLayout {
                                id: departure
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 6
                                LineChip {
                                    line: departure.modelData.line
                                    mode: departure.modelData.mode
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: departure.modelData.destination
                                    font.strikeout: departure.modelData.cancelled
                                    color: Appearance.colors.colOnLayer1
                                }
                                StyledText {
                                    visible: departure.modelData.platform !== ""
                                    text: `${Translation.tr("Pl.")} ${departure.modelData.platform}`
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: departure.modelData.platformChanged ? Appearance.colors.colError : Appearance.colors.colSubtext
                                }
                                TimeText {
                                    planned: departure.modelData.planned
                                    delay: departure.modelData.delay
                                    cancelled: departure.modelData.cancelled
                                }
                                StyledText {
                                    Layout.preferredWidth: 52
                                    horizontalAlignment: Text.AlignRight
                                    text: departure.modelData.cancelled ? Translation.tr("cancelled")
                                        : TransitData.until(departure.modelData.estimated ?? departure.modelData.planned, Transit.now)
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: departure.modelData.cancelled ? Appearance.colors.colError : Appearance.colors.colOnLayer1
                                }
                                MaterialSymbol {
                                    visible: !!Transit.pinnedDeparture && Transit.isPinned(TransitData.boarding(departure.modelData, card.source))
                                    text: "keep"
                                    fill: 1
                                    iconSize: 16
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }

                        Repeater { // Disruption notices: the headline, all of it in the details
                            model: card.expanded ? card.notices : card.notices.slice(0, 1)
                            delegate: RowLayout {
                                id: notice
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 4
                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignTop
                                    text: "warning"
                                    iconSize: 14
                                    color: Appearance.colors.colError
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: card.expanded ? Text.Wrap : Text.NoWrap
                                    elide: card.expanded ? Text.ElideNone : Text.ElideRight
                                    text: card.expanded && notice.modelData.text ? `${notice.modelData.title}\n${notice.modelData.text}` : notice.modelData.title
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }
                    }
                }
            }

            StyledText { // Nothing saved yet
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: 8
                visible: !root.picking && root.adding === "" && root.items.length === 0
                text: root.routesTab ? Translation.tr("No routes yet: / adds one") : Translation.tr("No stations yet: / adds one")
                color: Appearance.colors.colSubtext
            }
        }
    }

    component TimeText: Row {
        id: timeText
        required property var planned
        required property var delay
        required property bool cancelled
        spacing: 3
        StyledText {
            text: timeText.planned ? TransitData.clock(timeText.planned) : ""
            font.family: Appearance.font.family.numbers
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.strikeout: timeText.cancelled
            color: Appearance.colors.colOnLayer1
        }
        StyledText {
            visible: text !== ""
            text: root.delayText(timeText.delay)
            font.family: Appearance.font.family.numbers
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: (timeText.delay ?? 0) >= 3 ? Appearance.colors.colError : Appearance.colors.colSubtext
        }
    }
}
