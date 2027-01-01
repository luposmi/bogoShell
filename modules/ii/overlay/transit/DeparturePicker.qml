pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "transit.js" as TransitData

ColumnLayout {
    id: root
    required property bool focused
    property var source: null
    signal back()
    readonly property var result: source ? Transit.results[source.key] : null
    readonly property var pin: Transit.pinnedDeparture
    readonly property bool ownPin: !!pin && (source?.key === pin.source.key || source?.key === pin.watchKey)
    readonly property var selected: entries[cursor] ?? null
    readonly property var ticket: ownPin || Transit.isPinned(selected) ? pin : selected
    property var entries: []
    property int cursor: 0
    spacing: 6

    // Keep an identity, not a row number, through list reorder and delay updates.
    function rebuild(initial = false) {
        const previous = initial ? root.pin : root.selected;
        const now = Transit.now;
        const items = root.source ? TransitData.boardings(root.result?.items ?? [], root.source)
            .filter(event => TransitData.departureTime(event) > now - 30000) : [];
        if (root.ownPin) {
            const index = items.findIndex(event => Transit.isPinned(event));
            if (index >= 0)
                items[index] = root.pin;
            else
                items.unshift(root.pin); // Still accessible after falling out of the route results
        }
        const found = items.findIndex(event => TransitData.sameDeparture(event, previous));
        const first = items.findIndex(event => !event.cancelled && TransitData.departureTime(event) > now);
        root.entries = items;
        root.select(found >= 0 ? found : initial ? Math.max(first, 0) : root.cursor);
    }
    function select(index) {
        root.cursor = Math.max(0, Math.min(index, root.entries.length - 1));
        if (root.entries.length)
            list.positionViewAtIndex(root.cursor, ListView.Contain);
    }
    function show(item) {
        root.source = item;
        root.rebuild(true);
        Qt.callLater(() => root.select(root.cursor));
    }
    function refresh() {
        Transit.refresh(root.source.key);
        if (root.ownPin && root.pin.watchKey !== root.source.key)
            Transit.refresh(root.pin.watchKey);
    }
    onSourceChanged: if (!source) entries = []
    onResultChanged: if (source) Qt.callLater(root.rebuild)
    onPinChanged: if (source) Qt.callLater(root.rebuild)
    Connections {
        target: Transit
        enabled: !!root.source
        function onNowChanged() {
            if (root.entries.some(event => TransitData.departureTime(event) <= Transit.now - 30000))
                root.rebuild();
        }
    }

    RowLayout {
        Layout.fillWidth: true
        RippleButton {
            focusPolicy: Qt.NoFocus
            implicitWidth: 32
            implicitHeight: 32
            onClicked: root.back()
            contentItem: MaterialSymbol {
                text: "arrow_back"
                iconSize: 20
                horizontalAlignment: Text.AlignHCenter
            }
        }
        StyledText {
            Layout.fillWidth: true
            text: root.source?.name ?? ""
            font.weight: Font.Bold
            font.pixelSize: Appearance.font.pixelSize.large
            elide: Text.ElideRight
        }
        StyledText {
            text: root.result?.loading ? Translation.tr("Loading…") : TransitData.clock(Transit.now)
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smallie
        }
        RippleButton {
            focusPolicy: Qt.NoFocus
            implicitWidth: 32
            implicitHeight: 32
            onClicked: root.back()
            contentItem: MaterialSymbol {
                text: "close_fullscreen"
                iconSize: 18
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
    DepartureTicket {
        Layout.fillWidth: true
        visible: !!root.ticket
        departure: root.ticket
        pinned: Transit.isPinned(root.ticket)
    }
    StyledText {
        Layout.fillWidth: true
        visible: !!root.result?.error || !root.entries.length
        text: root.result?.error || (root.result?.loading ? "" : Translation.tr("No departures"))
        color: root.result?.error ? Appearance.colors.colError : Appearance.colors.colSubtext
        font.pixelSize: Appearance.font.pixelSize.smaller
    }
    ListView {
        id: list
        objectName: "trainList"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: root.entries
        delegate: RippleButton {
            id: row
            required property int index
            required property var modelData
            readonly property bool pinned: Transit.isPinned(modelData)
            focusPolicy: Qt.NoFocus
            width: list.width
            implicitHeight: 38
            buttonRadius: Appearance.rounding.verysmall
            colBackground: "transparent"
            onClicked: {
                root.select(index);
                Transit.togglePin(modelData);
            }
            SelectionHighlight {
                visible: row.index === root.cursor
                focused: root.focused
            }
            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                spacing: 7
                LineChip {
                    line: row.modelData.line
                    mode: row.modelData.mode
                }
                StyledText {
                    Layout.fillWidth: true
                    text: row.modelData.destination
                    elide: Text.ElideRight
                    font.weight: row.pinned ? Font.Bold : Font.Normal
                    font.strikeout: row.modelData.cancelled
                }
                StyledText {
                    visible: !!row.modelData.platform
                    text: Translation.tr("Pl. %1").arg(row.modelData.platform)
                    color: row.modelData.platformChanged ? Appearance.colors.colError : Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
                StyledText {
                    text: TransitData.clock(row.modelData.planned)
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    font.strikeout: row.modelData.cancelled
                }
                StyledText {
                    Layout.preferredWidth: 26
                    text: row.modelData.delay ? (row.modelData.delay > 0 ? "+" : "") + row.modelData.delay : ""
                    color: Appearance.colors.colError
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
                StyledText {
                    Layout.preferredWidth: 65
                    horizontalAlignment: Text.AlignRight
                    text: row.modelData.cancelled ? Translation.tr("Cancelled") : TransitData.until(TransitData.departureTime(row.modelData), Transit.now)
                    color: row.pinned || row.modelData.cancelled ? Transit.statusColor(row.modelData) : Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    font.weight: row.pinned ? Font.Bold : Font.Normal
                }
                MaterialSymbol {
                    text: "keep"
                    opacity: row.pinned ? 1 : 0
                    fill: 1
                    iconSize: 16
                    color: Appearance.colors.colPrimary
                }
            }
        }
    }
}
