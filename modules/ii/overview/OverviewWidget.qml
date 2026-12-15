pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Workspaces as a grid of wide tiles (OverviewTile). Windows keep their real positions and sizes;
// a scrolling workspace's columns outside the screen stay inside its tile, which scrolls sideways.
Item {
    id: root
    required property var screen
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    // Clamp to avoid lock-screen temp workspace (2147483647 - N) leaking into UI
    readonly property int effectiveActiveWorkspaceId: Math.max(1, Math.min(100, monitor?.activeWorkspace?.id ?? 1))
    readonly property int workspacesShown: Config.options.overview.rows * Config.options.overview.columns
    readonly property int workspaceGroup: Math.floor((effectiveActiveWorkspaceId - 1) / workspacesShown)
    readonly property int firstWorkspace: workspaceGroup * workspacesShown + 1
    readonly property int tilesPerRow: Math.max(1, Config.options.overview.tilesPerRow ?? 2)
    readonly property int smallTilesPerRow: Math.max(1, Config.options.overview.smallTilesPerRow ?? 5)
    property var windowByAddress: HyprlandData.windowByAddress
    property var monitorData: HyprlandData.monitors.find(m => m.id === root.monitor?.id)
    property real scale: Config.options.overview.scale
    property color activeBorderColor: Appearance.colors.colSecondary

    // The screen area windows tile into (monitor minus bars), in logical pixels
    readonly property bool rotated: (monitorData?.transform ?? 0) % 2 === 1
    readonly property var reserved: monitorData?.reserved ?? [0, 0, 0, 0]
    readonly property real monitorWidth: (rotated ? monitor.height : monitor.width) / monitor.scale
    readonly property real monitorHeight: (rotated ? monitor.width : monitor.height) / monitor.scale
    readonly property real areaWidth: ((rotated ? monitor.height : monitor.width) - reserved[0] - reserved[2]) / monitor.scale
    readonly property real areaHeight: ((rotated ? monitor.width : monitor.height) - reserved[1] - reserved[3]) / monitor.scale
    readonly property real frameWidth: areaWidth * scale
    readonly property real tileHeight: areaHeight * scale

    readonly property real padding: 10
    readonly property real spacing: 6
    readonly property real tileRadius: Appearance.rounding.small
    readonly property real tileWidth: Math.max(frameWidth, Math.floor((monitorWidth * Config.options.overview.widthRatio
        - Appearance.sizes.elevationMargin * 2 - padding * 2 - spacing * (tilesPerRow - 1)) / tilesPerRow))
    readonly property real gridWidth: tileWidth * tilesPerRow + spacing * (tilesPerRow - 1)
    readonly property real smallTileWidth: Math.min(frameWidth, Math.floor((gridWidth - spacing * (smallTilesPerRow - 1)) / smallTilesPerRow))
    readonly property real smallTileHeight: areaHeight * smallTileWidth / areaWidth
    readonly property real gridHeight: tileLayout.height

    // Workspaces wider than the screen get a wide, scrolling tile
    readonly property var workspaceWide: {
        const wide = [];
        for (let i = 0; i < root.workspacesShown; i++) {
            let minX = 0;
            let maxX = root.areaWidth;
            for (const w of (HyprlandData.windowList ?? [])) {
                if (w?.workspace?.id !== root.firstWorkspace + i)
                    continue;
                const r = windowRect(w);
                minX = Math.min(minX, r.x);
                maxX = Math.max(maxX, r.x + r.w);
            }
            wide.push(maxX - minX > root.areaWidth + 1);
        }
        return wide;
    }
    function isWide(ws) {
        return root.workspaceWide[ws - root.firstWorkspace] ?? false;
    }

    // Tiles fill rows in workspace order. Small tiles sit in a column grid of smallTilesPerRow
    // slots; those after a wide tile move to the row's rightmost slots, so they line up with
    // the small tiles of full rows (e.g. 4 and 5 above 9 and 10).
    readonly property var tileLayout: {
        const out = [];
        const slot = root.smallTileWidth + root.spacing;
        let row = [];
        let x = 0;
        let y = 0;
        let rowHeight = 0;
        const flush = () => {
            let lastWide = -1;
            row.forEach((t, j) => { if (t.wide) lastWide = j; });
            if (lastWide >= 0) {
                let k = root.smallTilesPerRow - 1;
                for (let j = row.length - 1; j > lastWide; j--, k--)
                    row[j].x = Math.max(k * slot, row[j].x);
            }
            for (const t of row)
                out[t.i] = { x: t.x, y: y };
            y += rowHeight + root.spacing;
            row = [];
            x = 0;
            rowHeight = 0;
        };
        for (let i = 0; i < root.workspacesShown; i++) {
            const wide = root.workspaceWide[i];
            const w = wide ? root.tileWidth : root.smallTileWidth;
            if (row.length > 0 && x + w > root.gridWidth + 0.5)
                flush();
            row.push({ i: i, wide: wide, x: x });
            x += w + root.spacing;
            rowHeight = Math.max(rowHeight, wide ? root.tileHeight : root.smallTileHeight);
        }
        if (row.length > 0)
            flush();
        return { tiles: out, height: Math.max(0, y - root.spacing) };
    }
    readonly property real maxGridHeight: monitorHeight * Config.options.overview.heightRatio - Appearance.sizes.elevationMargin * 2 - padding * 2
    readonly property bool overflowing: gridHeight > maxGridHeight + 1
    property real workspaceNumberSize: 250 * monitor.scale

    property int draggingFromWorkspace: -1
    property int draggingTargetWorkspace: -1
    property string draggingAddress: ""
    property string selectedWindowAddress: ""
    readonly property alias dragProxy: dragProxy

    implicitWidth: gridWidth + padding * 2 + Appearance.sizes.elevationMargin * 2
    implicitHeight: tilesFlick.height + padding * 2 + Appearance.sizes.elevationMargin * 2

    // ---- Geometry -------------------------------------------------------------------------

    // A window's rectangle in logical pixels relative to the screen area of its monitor,
    // converted to this monitor's size when it lives on another one
    function windowRect(win) {
        const mon = HyprlandData.monitors.find(m => m.id === win?.monitor) ?? root.monitorData;
        if (!win || !mon)
            return { x: 0, y: 0, w: 0, h: 0 };
        const monW = (mon.transform & 1) ? mon.height : mon.width;
        const monH = (mon.transform & 1) ? mon.width : mon.height;
        const ownW = (root.monitorData?.transform & 1) ? root.monitorData?.height : root.monitorData?.width;
        const ownH = (root.monitorData?.transform & 1) ? root.monitorData?.width : root.monitorData?.height;
        const rx = (ownW * mon.scale) / (monW * (root.monitorData?.scale ?? 1));
        const ry = (ownH * mon.scale) / (monH * (root.monitorData?.scale ?? 1));
        return {
            x: (win.at[0] - mon.x - mon.reserved[0]) * rx,
            y: (win.at[1] - mon.y - mon.reserved[1]) * ry,
            w: win.size[0] * rx,
            h: win.size[1] * ry
        };
    }

    function tileIndex(ws) {
        const i = ws - root.firstWorkspace;
        return (i >= 0 && i < root.workspacesShown) ? i : -1;
    }
    function tileFor(ws) {
        const i = tileIndex(ws);
        return i < 0 ? null : tileRepeater.itemAt(i);
    }
    // The workspace whose tile lies next to ws's tile in a direction, by position in the flow
    // (tiles differ in width, so rows hold different numbers of them); -1 if there is none.
    // With occupiedOnly, empty workspaces are skipped: the nearest row that has windows wins.
    function tileNeighbor(ws, dx, dy, occupiedOnly) {
        const from = tileFor(ws);
        if (!from)
            return -1;
        const fromCenter = from.x + from.width / 2;
        let best = -1;
        let bestScore = Infinity;
        for (let i = 0; i < root.workspacesShown; i++) {
            const t = tileRepeater.itemAt(i);
            if (!t || t === from || (occupiedOnly && t.windows.length === 0))
                continue;
            let score;
            if (dx !== 0) {
                if (Math.abs(t.y - from.y) > 1 || (t.x - from.x) * dx <= 0)
                    continue;
                score = Math.abs(t.x - from.x);
            } else {
                if ((t.y - from.y) * dy <= 1)
                    continue;
                // Nearest row first, then the tile overlapping the column best
                score = Math.abs(t.y - from.y) * 10000 + Math.abs(t.x + t.width / 2 - fromCenter);
            }
            if (score < bestScore) {
                bestScore = score;
                best = root.firstWorkspace + i;
            }
        }
        return best;
    }

    function scrollTilesTo(y, animate) {
        const target = Math.max(0, Math.min(y, tilesFlick.contentHeight - tilesFlick.height));
        verticalAnimation.stop();
        if (animate && Math.abs(target - tilesFlick.contentY) > 1) {
            verticalAnimation.to = target;
            verticalAnimation.start();
        } else {
            tilesFlick.contentY = target;
        }
    }
    function scrollTilesBy(dy) {
        scrollTilesTo((verticalAnimation.running ? verticalAnimation.to : tilesFlick.contentY) + dy, false);
    }
    function revealTile(tile, animate) {
        if (!tile)
            return;
        const top = verticalAnimation.running ? verticalAnimation.to : tilesFlick.contentY;
        if (tile.y < top)
            scrollTilesTo(tile.y, animate);
        else if (tile.y + tile.height > top + tilesFlick.height)
            scrollTilesTo(tile.y + tile.height - tilesFlick.height, animate);
    }
    function revealSelection(animate) {
        const win = windowByAddress[root.selectedWindowAddress];
        const tile = tileFor(win?.workspace?.id ?? -1);
        if (!tile)
            return;
        tile.reveal(windowRect(win), animate);
        revealTile(tile, animate);
    }
    onSelectedWindowAddressChanged: revealSelection(true)

    // ---- Selection --------------------------------------------------------------------------

    function entry(win) {
        const r = windowRect(win);
        return { addr: win.address, ws: win.workspace.id, x: r.x, y: r.y, w: r.w, h: r.h, cx: r.x + r.w / 2, cy: r.y + r.h / 2 };
    }
    function entriesIn(ws) {
        return (HyprlandData.windowList ?? []).filter(w => w?.workspace?.id === ws).map(w => entry(w));
    }

    function initSelection() {
        const inGroup = w => w && tileIndex(w.workspace?.id ?? -1) >= 0;
        const clients = HyprlandData.windowList ?? [];
        const activeWin = clients.find(w => w?.focusHistoryID === 0);
        if (inGroup(activeWin)) {
            root.selectedWindowAddress = activeWin.address;
        } else {
            const pick = pickInWorkspace(root.effectiveActiveWorkspaceId, 0, 0);
            root.selectedWindowAddress = pick?.addr ?? (clients.find(inGroup)?.address ?? "");
        }
        revealSelection(false);
        revealTile(tileFor(root.effectiveActiveWorkspaceId), false);
        if (root.selectedWindowAddress)
            root.selectionInitialized = true;
    }

    // Closest window in a direction within the same workspace (positions in logical pixels)
    function neighborInWorkspace(current, dx, dy) {
        let best = null;
        let bestScore = Infinity;
        for (const cand of entriesIn(current.ws)) {
            if (cand.addr === current.addr)
                continue;
            const vx = cand.cx - current.cx;
            const vy = cand.cy - current.cy;
            const primary = dx !== 0 ? vx * dx : vy * dy;
            if (primary <= 2)
                continue;
            const score = primary + (dx !== 0 ? Math.abs(vy) : Math.abs(vx)) * 2.5;
            if (score < bestScore) {
                bestScore = score;
                best = cand;
            }
        }
        return best;
    }

    // The window to land on when entering a workspace's tile: among the windows in its
    // visible part, the nearest edge one for sideways moves, else the one nearest the middle
    function pickInWorkspace(ws, dx, dy) {
        const list = entriesIn(ws);
        if (list.length === 0)
            return null;
        const tile = tileFor(ws);
        let pool = list;
        let middle = root.areaWidth / 2;
        if (tile) {
            const left = (tile.contentX - tile.originX) / tile.contentScale;
            const right = left + tile.width / tile.contentScale;
            middle = (left + right) / 2;
            const visible = list.filter(e => e.x + e.w > left + 1 && e.x < right - 1);
            if (visible.length > 0)
                pool = visible;
        }
        const by = (key, sign) => pool.reduce((a, b) => (sign * key(b) < sign * key(a) ? b : a));
        if (dx > 0)
            return by(e => e.x + e.y / 10000, 1);
        if (dx < 0)
            return by(e => e.x + e.w - e.y / 10000, -1);
        return by(e => Math.abs(e.cx - middle) * 10000 + (dy < 0 ? -e.y : e.y), 1);
    }

    function selectWindowInDirection(dx, dy) {
        const win = windowByAddress[root.selectedWindowAddress];
        if (!win || tileIndex(win.workspace?.id ?? -1) < 0) {
            // Nothing selected, e.g. on an empty workspace: move on from the active workspace's tile
            const ws = root.effectiveActiveWorkspaceId;
            if (tileIndex(ws) < 0) {
                initSelection();
                return;
            }
            const pick = pickInWorkspace(tileNeighbor(ws, dx, dy, true), dx, dy);
            if (pick)
                root.selectedWindowAddress = pick.addr;
            return;
        }
        const current = entry(win);
        const near = neighborInWorkspace(current, dx, dy);
        if (near) {
            root.selectedWindowAddress = near.addr;
            return;
        }
        // Leave the workspace: nearest tile in that direction that has windows
        const pick = pickInWorkspace(tileNeighbor(current.ws, dx, dy, true), dx, dy);
        if (pick)
            root.selectedWindowAddress = pick.addr;
    }

    function selectInWorkspace(ws) {
        const pick = pickInWorkspace(ws, 0, 0);
        root.selectedWindowAddress = pick?.addr ?? "";
        if (!pick)
            revealTile(tileFor(ws), true);
    }

    // Switch to the window itself, not only its workspace: focus it once the overview has
    // released the keyboard, and scroll a scrolling workspace to it (shared with window search)
    function focusWindow(address) {
        if (address && windowByAddress[address])
            WindowFocus.focusAfterClose(address, "quickshell:overview");
        GlobalStates.overviewOpen = false;
    }
    function focusSelectedWindow() {
        focusWindow(root.selectedWindowAddress);
    }

    // ---- Editing ----------------------------------------------------------------------------

    Timer {
        id: refreshWindowListTimer
        interval: 60
        repeat: false
        onTriggered: {
            HyprlandData.updateWindowList();
            revealAfterRefresh.restart();
        }
    }
    Timer {
        id: revealAfterRefresh
        interval: 150
        onTriggered: root.revealSelection(true)
    }

    function moveSelectedWindowInDirection(dx, dy) {
        const addr = root.selectedWindowAddress;
        const win = addr ? windowByAddress[addr] : null;
        if (!win)
            return;
        // Swap with the neighbour on the same workspace, else move to the adjacent tile's workspace
        const neighbor = neighborInWorkspace(entry(win), dx, dy);
        if (neighbor) {
            Hyprland.dispatch(`hl.dsp.window.swap({ window = "address:${addr}", with = "address:${neighbor.addr}" })`);
        } else {
            const ws = tileNeighbor(win.workspace?.id ?? -1, dx, dy);
            if (ws < 0)
                return;
            Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${ws}, follow = false, window = "address:${addr}" })`);
        }
        refreshWindowListTimer.restart();
    }

    function moveActiveWorkspaceInDirection(dx, dy) {
        const ws = tileNeighbor(root.effectiveActiveWorkspaceId, dx, dy);
        if (ws < 0)
            return;
        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${ws} })`);
        root.selectInWorkspace(ws);
    }

    // Launch an app into the selected window's workspace, next to it, while the overview stays open.
    // The new window gets selected once it shows up.
    property int launchWorkspace: -1
    property var launchKnownAddresses: []
    function openLauncher(stacked) {
        const win = windowByAddress[root.selectedWindowAddress];
        if (win) // New windows open next to the focused one; the overview stays open
            WindowFocus.focus(win.address);
        root.launchWorkspace = win?.workspace?.id ?? root.effectiveActiveWorkspaceId;
        root.launchKnownAddresses = (HyprlandData.windowList ?? []).map(w => w.address);
        launchSelectTimeout.restart();
        // After the key event: opening another keyboard-grabbing surface inside the key handler
        // took the whole shell down
        const anchor = win?.address ?? "";
        Qt.callLater(() => GlobalStates.launcherRequested(stacked, anchor));
    }
    Timer {
        id: launchSelectTimeout
        interval: 20000
        onTriggered: root.launchWorkspace = -1
    }
    Connections {
        target: HyprlandData
        enabled: root.launchWorkspace !== -1
        function onWindowListChanged() {
            const opened = (HyprlandData.windowList ?? []).find(w => w?.workspace?.id === root.launchWorkspace
                && !root.launchKnownAddresses.includes(w.address));
            if (!opened)
                return;
            root.launchWorkspace = -1;
            root.selectedWindowAddress = opened.address;
        }
    }

    // ---- Dragging ---------------------------------------------------------------------------
    // The dragged window is drawn by a proxy above all tiles, so it can leave its clipped tile.

    function prepareDrag(window, workspaceId, mouseX, mouseY) {
        const p = window.mapToItem(root, 0, 0);
        dragProxy.x = p.x;
        dragProxy.y = p.y;
        dragProxy.width = window.width;
        dragProxy.height = window.height;
        dragProxy.toplevel = window.toplevel;
        dragProxy.iconPath = window.iconPath;
        dragProxy.address = window.address;
        dragProxy.Drag.hotSpot.x = mouseX;
        dragProxy.Drag.hotSpot.y = mouseY;
        root.draggingFromWorkspace = workspaceId;
    }
    function startDrag() {
        root.draggingAddress = dragProxy.address;
        dragProxy.Drag.active = true;
    }
    function finishDrag() {
        const address = dragProxy.address;
        const from = root.draggingFromWorkspace;
        const target = root.draggingTargetWorkspace;
        const dragged = dragProxy.Drag.active;
        const proxyPos = dragged ? dragProxy.mapToItem(tileFor(from)?.contentItem ?? root, 0, 0) : null;
        dragProxy.Drag.active = false;
        root.draggingAddress = "";
        root.draggingFromWorkspace = -1;
        root.draggingTargetWorkspace = -1;
        dragProxy.toplevel = null;
        if (!dragged)
            return;
        const win = windowByAddress[address];
        if (target !== -1 && target !== from) {
            Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${target}, follow = false, window = "address:${address}" })`);
            refreshWindowListTimer.restart();
        } else if (target === from && win?.floating) {
            const tile = tileFor(from);
            const x = (proxyPos.x - tile.originX) / tile.contentScale + root.reserved[0];
            const y = proxyPos.y / tile.contentScale + root.reserved[1];
            Hyprland.dispatch(`hl.dsp.window.move({ x = "${Math.round(x)}", y = "${Math.round(y)}", window = "address:${address}" })`);
            refreshWindowListTimer.restart();
        }
    }

    // ---- Keys -------------------------------------------------------------------------------

    function digitFromKeyEvent(event) {
        // Wayland/XKB hardware scancodes 10..19 are physical keys 1..9, 0 regardless of Shift or keymap
        const sc = event.nativeScanCode;
        if (sc >= 10 && sc <= 18) return sc - 9;
        if (sc === 19) return 10;

        // Direct Qt key codes (unshifted or numpad)
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) return event.key - Qt.Key_0;
        if (event.key === Qt.Key_0) return 10;

        // Fallback for shifted US/DE symbols if nativeScanCode is unavailable
        const shiftedMap = {
            "!": 1, "@": 2, "\"": 2, "#": 3, "§": 3, "$": 4,
            "%": 5, "^": 6, "&": 7, "/": 7, "*": 8, "(": 9, ")": 10, "=": 10
        };
        if (event.text && shiftedMap[event.text] !== undefined)
            return shiftedMap[event.text];
        return 0;
    }

    function handleKeyPressed(event) {
        if (event.key === Qt.Key_Escape) {
            GlobalStates.overviewOpen = false;
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.focusSelectedWindow();
            event.accepted = true;
            return;
        }
        const shifted = !!(event.modifiers & Qt.ShiftModifier);
        const ctrl = !!(event.modifiers & Qt.ControlModifier);
        const directions = [
            [[Qt.Key_Left, Qt.Key_H], -1, 0],
            [[Qt.Key_Right, Qt.Key_L], 1, 0],
            [[Qt.Key_Up, Qt.Key_K], 0, -1],
            [[Qt.Key_Down, Qt.Key_J], 0, 1]
        ];
        for (const [keys, dx, dy] of directions) {
            if (!keys.includes(event.key))
                continue;
            if (ctrl) root.moveActiveWorkspaceInDirection(dx, dy);
            else if (shifted) root.moveSelectedWindowInDirection(dx, dy);
            else root.selectWindowInDirection(dx, dy);
            event.accepted = true;
            return;
        }
        if (!ctrl && event.key === Qt.Key_D) {
            root.openLauncher(shifted);
            event.accepted = true;
            return;
        }
        if (!shifted && !ctrl && event.key === Qt.Key_C && root.selectedWindowAddress) {
            Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${root.selectedWindowAddress}" })`);
            refreshWindowListTimer.restart();
            event.accepted = true;
            return;
        }
        if (!shifted && !ctrl && event.key === Qt.Key_V && root.selectedWindowAddress) {
            Hyprland.dispatch(`hl.dsp.window.float({ action = "toggle", window = "address:${root.selectedWindowAddress}" })`);
            refreshWindowListTimer.restart();
            event.accepted = true;
            return;
        }

        const digit = root.digitFromKeyEvent(event);
        if (digit > 0) {
            const targetWs = root.workspaceGroup * root.workspacesShown + digit;
            if (shifted) {
                if (root.selectedWindowAddress) {
                    Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWs}, follow = false, window = "address:${root.selectedWindowAddress}" })`);
                    refreshWindowListTimer.restart();
                }
            } else {
                Hyprland.dispatch(`hl.dsp.focus({ workspace = ${targetWs} })`);
                root.selectInWorkspace(targetWs);
            }
            event.accepted = true;
            return;
        }
    }

    Component.onCompleted: Qt.callLater(() => root.initSelection())
    // The window list can arrive after the overview opened. Only that first selection is
    // retried: later an empty selection is deliberate (an empty workspace chosen with a digit),
    // and replacing it would make D launch on the previously focused window's workspace.
    property bool selectionInitialized: false
    Connections {
        target: HyprlandData
        enabled: !root.selectionInitialized
        function onWindowListChanged() {
            Qt.callLater(() => root.initSelection());
        }
    }

    // ---- Layout -----------------------------------------------------------------------------

    Rectangle { // Frosted-glass overview background matching other menus
        id: overviewBackground
        anchors.fill: parent
        anchors.margins: Appearance.sizes.elevationMargin
        radius: root.tileRadius + root.padding
        color: Appearance.colors.colMenuBackground
        border.width: 1
        border.color: Appearance.colors.colMenuBorder

        Flickable {
            id: tilesFlick
            x: root.padding
            y: root.padding
            width: root.gridWidth
            height: Math.min(root.gridHeight, root.maxGridHeight)
            contentWidth: width
            contentHeight: root.gridHeight
            clip: true
            interactive: false // Wheel scrolling is handled by the tiles

            NumberAnimation {
                id: verticalAnimation
                target: tilesFlick
                property: "contentY"
                duration: 200
                easing.type: Easing.OutCubic
            }

            Item {
                id: tileArea
                width: root.gridWidth
                height: root.gridHeight

                Repeater {
                    id: tileRepeater
                    model: root.workspacesShown
                    delegate: OverviewTile {
                        id: tileDelegate
                        required property int index
                        overview: root
                        workspaceId: root.firstWorkspace + index
                        x: root.tileLayout.tiles[index]?.x ?? 0
                        y: root.tileLayout.tiles[index]?.y ?? 0
                        width: wide ? root.tileWidth : root.smallTileWidth
                        height: wide ? root.tileHeight : root.smallTileHeight
                    }
                }
            }
        }

        Rectangle { // Vertical scroll position, while not all rows fit
            visible: root.overflowing
            anchors.right: parent.right
            anchors.rightMargin: 3
            width: 3
            radius: 1.5
            color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.6)
            height: tilesFlick.height * tilesFlick.height / Math.max(1, tilesFlick.contentHeight)
            y: tilesFlick.y + tilesFlick.contentY * tilesFlick.height / Math.max(1, tilesFlick.contentHeight)
        }
    }

    Item { // Dragged window, above every tile
        id: dragProxy
        property var toplevel: null
        property string address: ""
        property string iconPath: ""
        visible: Drag.active
        z: 1000
        opacity: 0.85

        Loader {
            anchors.fill: parent
            active: dragProxy.visible && dragProxy.toplevel !== null
            sourceComponent: ScreencopyView {
                captureSource: dragProxy.toplevel
                live: true
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: Appearance.rounding.small
            color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.85)
            border.width: 2
            border.color: Appearance.colors.colPrimaryContainer
        }
        StyledImage {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) * 0.35
            height: width
            mipmap: true
            source: dragProxy.iconPath
        }
    }
}
