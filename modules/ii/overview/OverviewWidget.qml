pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root
    required property var screen
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    readonly property var toplevels: ToplevelManager.toplevels
    // Clamp to avoid lock-screen temp workspace (2147483647 - N) leaking into UI
    readonly property int effectiveActiveWorkspaceId: Math.max(1, Math.min(100, monitor?.activeWorkspace?.id ?? 1))
    readonly property int workspacesShown: Config.options.overview.rows * Config.options.overview.columns
    readonly property int workspaceGroup: Math.floor((effectiveActiveWorkspaceId - 1) / workspacesShown)
    property bool monitorIsFocused: (Hyprland.focusedMonitor?.name == monitor.name)
    property var windows: HyprlandData.windowList
    property var windowByAddress: HyprlandData.windowByAddress
    property var windowAddresses: HyprlandData.addresses
    property var monitorData: HyprlandData.monitors.find(m => m.id === root.monitor?.id)
    property real scale: Config.options.overview.scale
    property color activeBorderColor: Appearance.colors.colSecondary

    property real workspaceImplicitWidth: (monitorData?.transform % 2 === 1) ? 
        ((monitor.height - monitorData?.reserved[0] - monitorData?.reserved[2]) * root.scale / monitor.scale) :
        ((monitor.width - monitorData?.reserved[0] - monitorData?.reserved[2]) * root.scale / monitor.scale)
    property real workspaceImplicitHeight: (monitorData?.transform % 2 === 1) ? 
        ((monitor.width - monitorData?.reserved[1] - monitorData?.reserved[3]) * root.scale / monitor.scale) :
        ((monitor.height - monitorData?.reserved[1] - monitorData?.reserved[3]) * root.scale / monitor.scale)
    property real largeWorkspaceRadius: Appearance.rounding.large
    property real smallWorkspaceRadius: Appearance.rounding.verysmall

    property real workspaceNumberMargin: 80
    property real workspaceNumberSize: 250 * monitor.scale
    property int workspaceZ: 0
    property int windowZ: 1
    property int windowDraggingZ: 99999
    property real workspaceSpacing: 5

    property int draggingFromWorkspace: -1
    property int draggingTargetWorkspace: -1
    property string selectedWindowAddress: ""

    function initSelection() {
        // Pick the actual active Hyprland window (focusHistoryID === 0) if it's in the current workspace group
        const clients = HyprlandData.windowList ?? [];
        const activeWin = clients.find(w => w && w.focusHistoryID === 0);
        if (activeWin && activeWin.address) {
            for (let i = 0; i < windowRepeater.count; i++) {
                const w = windowRepeater.itemAt(i);
                if (w && w.address === activeWin.address) {
                    root.selectedWindowAddress = activeWin.address;
                    return;
                }
            }
        }
        // Fallback: first window on active workspace, then any window in overview
        const activeWs = root.effectiveActiveWorkspaceId;
        let firstAny = "";
        for (let i = 0; i < windowRepeater.count; i++) {
            const w = windowRepeater.itemAt(i);
            if (!w || !w.address) continue;
            if (!firstAny) firstAny = w.address;
            if (w.windowData?.workspace?.id === activeWs) {
                root.selectedWindowAddress = w.address;
                return;
            }
        }
        root.selectedWindowAddress = firstAny;
    }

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

    function selectFirstWindowInWorkspace(wsId) {
        for (let i = 0; i < windowRepeater.count; i++) {
            const w = windowRepeater.itemAt(i);
            if (w && w.windowData?.workspace?.id === wsId) {
                root.selectedWindowAddress = w.address;
                return;
            }
        }
        root.selectedWindowAddress = "";
    }

    function findNeighborWindow(addr, dx, dy, sameWorkspaceOnly) {
        const items = [];
        let current = null;
        for (let i = 0; i < windowRepeater.count; i++) {
            const w = windowRepeater.itemAt(i);
            if (!w || !w.address) continue;
            const entry = {
                addr: w.address,
                cx: w.x + w.width / 2,
                cy: w.y + w.height / 2,
                ws: w.windowData?.workspace?.id ?? -1
            };
            items.push(entry);
            if (w.address === addr)
                current = entry;
        }
        if (!current)
            return null;

        let best = null;
        let bestScore = Infinity;
        for (let i = 0; i < items.length; i++) {
            const cand = items[i];
            if (cand.addr === current.addr) continue;
            if (sameWorkspaceOnly && cand.ws !== current.ws) continue;
            const vx = cand.cx - current.cx;
            const vy = cand.cy - current.cy;
            const primary = dx !== 0 ? vx * dx : vy * dy;
            if (primary <= 2) continue;
            const perp = dx !== 0 ? Math.abs(vy) : Math.abs(vx);
            const score = primary + perp * 2.5;
            if (score < bestScore) {
                bestScore = score;
                best = cand;
            }
        }
        return best;
    }

    function selectWindowInDirection(dx, dy) {
        if (!root.selectedWindowAddress || !windowByAddress[root.selectedWindowAddress]) {
            root.initSelection();
            return;
        }
        const best = root.findNeighborWindow(root.selectedWindowAddress, dx, dy, false);
        if (best) {
            root.selectedWindowAddress = best.addr;
        }
    }

    function focusSelectedWindow() {
        const addr = root.selectedWindowAddress;
        GlobalStates.overviewOpen = false;
        if (addr && windowByAddress[addr]) {
            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${addr}" })`);
        }
    }

    Timer {
        id: refreshWindowListTimer
        interval: 60
        repeat: false
        onTriggered: HyprlandData.updateWindowList()
    }

    function moveSelectedWindowInDirection(dx, dy) {
        const addr = root.selectedWindowAddress;
        const win = addr ? windowByAddress[addr] : null;
        if (!addr || !win)
            return;

        // First try swapping with a neighboring window on the same workspace by explicit address
        const sameWsNeighbor = root.findNeighborWindow(addr, dx, dy, true);
        if (sameWsNeighbor) {
            Hyprland.dispatch(`hl.dsp.window.swap({ window = "address:${addr}", with = "address:${sameWsNeighbor.addr}" })`);
            refreshWindowListTimer.restart();
            return;
        }

        // At the workspace edge: move window into the adjacent workspace cell in the overview grid
        const curWs = win.workspace?.id ?? -1;
        if (curWs > 0) {
            const newRow = root.getWsRow(curWs) + dy;
            const newCol = root.getWsColumn(curWs) + dx;
            if (newRow >= 0 && newRow < Config.options.overview.rows && newCol >= 0 && newCol < Config.options.overview.columns) {
                const targetWs = root.workspaceGroup * root.workspacesShown + root.getWsInCell(newRow, newCol);
                Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWs}, follow = false, window = "address:${addr}" })`);
                refreshWindowListTimer.restart();
            }
        }
    }

    function moveActiveWorkspaceInDirection(dx, dy) {
        const curWs = root.effectiveActiveWorkspaceId;
        const newRow = root.getWsRow(curWs) + dy;
        const newCol = root.getWsColumn(curWs) + dx;
        if (newRow < 0 || newRow >= Config.options.overview.rows || newCol < 0 || newCol >= Config.options.overview.columns)
            return;
        const targetWs = root.workspaceGroup * root.workspacesShown + root.getWsInCell(newRow, newCol);
        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${targetWs} })`);
        root.selectFirstWindowInWorkspace(targetWs);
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
        if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
            if (ctrl) root.moveActiveWorkspaceInDirection(-1, 0);
            else if (shifted) root.moveSelectedWindowInDirection(-1, 0);
            else root.selectWindowInDirection(-1, 0);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
            if (ctrl) root.moveActiveWorkspaceInDirection(1, 0);
            else if (shifted) root.moveSelectedWindowInDirection(1, 0);
            else root.selectWindowInDirection(1, 0);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            if (ctrl) root.moveActiveWorkspaceInDirection(0, -1);
            else if (shifted) root.moveSelectedWindowInDirection(0, -1);
            else root.selectWindowInDirection(0, -1);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
            if (ctrl) root.moveActiveWorkspaceInDirection(0, 1);
            else if (shifted) root.moveSelectedWindowInDirection(0, 1);
            else root.selectWindowInDirection(0, 1);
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
                root.selectFirstWindowInWorkspace(targetWs);
            }
            event.accepted = true;
            return;
        }
    }

    Component.onCompleted: {
        Qt.callLater(() => root.initSelection());
    }

    implicitWidth: overviewBackground.implicitWidth + Appearance.sizes.elevationMargin * 2
    implicitHeight: overviewBackground.implicitHeight + Appearance.sizes.elevationMargin * 2

    property Component windowComponent: OverviewWindow {}
    property list<OverviewWindow> windowWidgets: []
    
    function getWsRow(ws) {
        // 1-indexed workspace, 0-indexed row
        var normalRow = Math.floor((ws - 1) / Config.options.overview.columns) % Config.options.overview.rows;
        return (Config.options.overview.orderBottomUp ? Config.options.overview.rows - normalRow - 1 : normalRow);
    }
    function getWsColumn(ws) {
        // 1-indexed workspace, 0-indexed column
        var normalCol = (ws - 1) % Config.options.overview.columns;
        return (Config.options.overview.orderRightLeft ? Config.options.overview.columns - normalCol - 1 : normalCol);
    }
    function getWsInCell(ri, ci) {
        // 1-indexed workspace, 0-indexed row and column index
        return (Config.options.overview.orderBottomUp ? Config.options.overview.rows - ri - 1 : ri) * Config.options.overview.columns + (Config.options.overview.orderRightLeft ? Config.options.overview.columns - ci - 1 : ci) + 1
    }

    Rectangle { // Frosted-glass overview background matching other menus
        id: overviewBackground
        property real padding: 10
        anchors.fill: parent
        anchors.margins: Appearance.sizes.elevationMargin

        implicitWidth: workspaceColumnLayout.implicitWidth + padding * 2
        implicitHeight: workspaceColumnLayout.implicitHeight + padding * 2
        radius: root.largeWorkspaceRadius + padding
        color: Appearance.colors.colMenuBackground
        border.width: 1
        border.color: Appearance.colors.colMenuBorder

        Column { // Workspaces
            id: workspaceColumnLayout

            z: root.workspaceZ
            anchors.centerIn: parent
            spacing: workspaceSpacing
            
            Repeater {
                model: Config.options.overview.rows
                delegate: Row {
                    id: row
                    required property int index
                    spacing: workspaceSpacing

                    Repeater { // Workspace repeater
                        model: Config.options.overview.columns
                        Rectangle { // Workspace
                            id: workspace
                            required property int index
                            property int colIndex: index
                            property int workspaceValue: root.workspaceGroup * root.workspacesShown + getWsInCell(row.index, colIndex)
                            property color defaultWorkspaceColor: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLowest, 0.55)
                            property color hoveredWorkspaceColor: ColorUtils.mix(defaultWorkspaceColor, Appearance.colors.colLayer1Hover, 0.25)
                            property color hoveredBorderColor: Appearance.colors.colLayer2Hover
                            property bool hoveredWhileDragging: false

                            implicitWidth: root.workspaceImplicitWidth
                            implicitHeight: root.workspaceImplicitHeight
                            color: hoveredWhileDragging ? hoveredWorkspaceColor : defaultWorkspaceColor
                            property bool workspaceAtLeft: colIndex === 0
                            property bool workspaceAtRight: colIndex === Config.options.overview.columns - 1
                            property bool workspaceAtTop: row.index === 0
                            property bool workspaceAtBottom: row.index === Config.options.overview.rows - 1
                            topLeftRadius: (workspaceAtLeft && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                            topRightRadius: (workspaceAtRight && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                            bottomLeftRadius: (workspaceAtLeft && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                            bottomRightRadius: (workspaceAtRight && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                            border.width: 2
                            border.color: hoveredWhileDragging ? hoveredBorderColor : "transparent"

                            StyledText {
                                anchors.centerIn: parent
                                text: workspace.workspaceValue
                                font {
                                    pixelSize: root.workspaceNumberSize * root.scale
                                    weight: Font.DemiBold
                                    family: Appearance.font.family.expressive
                                }
                                color: Appearance.colors.colOnLayer1
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            MouseArea {
                                id: workspaceArea
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton
                                onPressed: {
                                    if (root.draggingTargetWorkspace === -1) {
                                        GlobalStates.overviewOpen = false
                                        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${workspace.workspaceValue} })`)
                                    }
                                }
                            }

                            DropArea {
                                anchors.fill: parent
                                onEntered: {
                                    root.draggingTargetWorkspace = workspace.workspaceValue
                                    if (root.draggingFromWorkspace == root.draggingTargetWorkspace) return;
                                    hoveredWhileDragging = true
                                }
                                onExited: {
                                    hoveredWhileDragging = false
                                    if (root.draggingTargetWorkspace == workspace.workspaceValue) root.draggingTargetWorkspace = -1
                                }
                            }

                        }
                    }
                }
            }
        }
    }

    Item { // Windows & focused workspace indicator (sibling so previews stay at 0.8 opacity)
        id: windowSpace
        anchors.centerIn: overviewBackground
        implicitWidth: workspaceColumnLayout.implicitWidth
        implicitHeight: workspaceColumnLayout.implicitHeight

            Repeater { // Window repeater
                id: windowRepeater
                model: ScriptModel {
                    values: {
                        // console.log(JSON.stringify(ToplevelManager.toplevels.values.map(t => t), null, 2))
                        return ToplevelManager.toplevels.values.filter((toplevel) => {
                            const address = `0x${toplevel.HyprlandToplevel?.address}`
                            var win = windowByAddress[address]
                            const inWorkspaceGroup = (root.workspaceGroup * root.workspacesShown < win?.workspace?.id && win?.workspace?.id <= (root.workspaceGroup + 1) * root.workspacesShown)
                            return inWorkspaceGroup;
                        })
                    }
                }
                delegate: OverviewWindow {
                    id: window
                    required property var modelData
                    property int monitorId: windowData?.monitor
                    property var monitor: HyprlandData.monitors.find(m => m.id == monitorId)
                    property var address: `0x${modelData.HyprlandToplevel.address}`
                    toplevel: modelData
                    monitorData: this.monitor
                    scale: root.scale
                    widgetMonitor: HyprlandData.monitors.find(m => m.id == root.monitor.id)
                    windowData: windowByAddress[address]
                    selected: address === root.selectedWindowAddress

                    property bool atInitPosition: (initX == x && initY == y)

                    // Offset on the canvas
                    property int workspaceColIndex: getWsColumn(windowData?.workspace.id)
                    property int workspaceRowIndex: getWsRow(windowData?.workspace.id)
                    xOffset: (root.workspaceImplicitWidth + workspaceSpacing) * workspaceColIndex
                    yOffset: (root.workspaceImplicitHeight + workspaceSpacing) * workspaceRowIndex
                    property real xWithinWorkspaceWidget: Math.max((windowData?.at[0] - (monitor?.x ?? 0) - monitorData?.reserved[0]) * root.scale, 0)
                    property real yWithinWorkspaceWidget: Math.max((windowData?.at[1] - (monitor?.y ?? 0) - monitorData?.reserved[1]) * root.scale, 0)

                    // Radius
                    property real minRadius: Appearance.rounding.small
                    property bool workspaceAtLeft: workspaceColIndex === 0
                    property bool workspaceAtRight: workspaceColIndex === Config.options.overview.columns - 1
                    property bool workspaceAtTop: workspaceRowIndex === 0
                    property bool workspaceAtBottom: workspaceRowIndex === Config.options.overview.rows - 1
                    property bool workspaceAtTopLeft: (workspaceAtLeft && workspaceAtTop) 
                    property bool workspaceAtTopRight: (workspaceAtRight && workspaceAtTop) 
                    property bool workspaceAtBottomLeft: (workspaceAtLeft && workspaceAtBottom) 
                    property bool workspaceAtBottomRight: (workspaceAtRight && workspaceAtBottom) 
                    property real distanceFromLeftEdge: xWithinWorkspaceWidget
                    property real distanceFromRightEdge: root.workspaceImplicitWidth - (xWithinWorkspaceWidget + targetWindowWidth)
                    property real distanceFromTopEdge: yWithinWorkspaceWidget
                    property real distanceFromBottomEdge: root.workspaceImplicitHeight - (yWithinWorkspaceWidget + targetWindowHeight)
                    property real distanceFromTopLeftCorner: Math.max(distanceFromLeftEdge, distanceFromTopEdge)
                    property real distanceFromTopRightCorner: Math.max(distanceFromRightEdge, distanceFromTopEdge)
                    property real distanceFromBottomLeftCorner: Math.max(distanceFromLeftEdge, distanceFromBottomEdge)
                    property real distanceFromBottomRightCorner: Math.max(distanceFromRightEdge, distanceFromBottomEdge)
                    topLeftRadius: Math.max((workspaceAtTopLeft ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - distanceFromTopLeftCorner, minRadius)
                    topRightRadius: Math.max((workspaceAtTopRight ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - distanceFromTopRightCorner, minRadius)
                    bottomLeftRadius: Math.max((workspaceAtBottomLeft ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - distanceFromBottomLeftCorner, minRadius)
                    bottomRightRadius: Math.max((workspaceAtBottomRight ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - distanceFromBottomRightCorner, minRadius)

                    Timer {
                        id: updateWindowPosition
                        interval: Config.options.hacks.arbitraryRaceConditionDelay
                        repeat: false
                        running: false
                        onTriggered: {
                            window.x = Math.round(xWithinWorkspaceWidget + xOffset)
                            window.y = Math.round(yWithinWorkspaceWidget + yOffset)
                        }
                    }

                    z: Drag.active ? root.windowDraggingZ : (root.windowZ + windowData?.floating + windowData?.fullscreen * 2)
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2
                    MouseArea {
                        id: dragArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: hovered = true // For hover color change
                        onExited: hovered = false // For hover color change
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        drag.target: parent
                        onPressed: (mouse) => {
                            root.draggingFromWorkspace = windowData?.workspace.id
                            window.pressed = true
                            window.Drag.active = true
                            window.Drag.source = window
                            window.Drag.hotSpot.x = mouse.x
                            window.Drag.hotSpot.y = mouse.y
                            // console.log(`[OverviewWindow] Dragging window ${windowData?.address} from position (${window.x}, ${window.y})`)
                        }
                        onReleased: {
                            const targetWorkspace = root.draggingTargetWorkspace
                            window.pressed = false
                            window.Drag.active = false
                            root.draggingFromWorkspace = -1
                            if (targetWorkspace !== -1 && targetWorkspace !== windowData?.workspace.id) {
                                Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWorkspace}, follow = false, window = "address:${window.windowData?.address}" })`)
                                updateWindowPosition.restart()
                            }
                            else {
                                if (!window.windowData.floating) {
                                    updateWindowPosition.restart()
                                    return
                                }
                                const percentageX = (window.x - xOffset) / root.workspaceImplicitWidth
                                const percentageY = (window.y - yOffset) / root.workspaceImplicitHeight
                                Hyprland.dispatch(`hl.dsp.window.move({ x = "${percentageX * root.screen.width}", y = "${percentageY * root.screen.height}", window = "address:${window.windowData?.address}" })`)
                            }
                        }
                        onClicked: (event) => {
                            if (!windowData) return;

                            if (event.button === Qt.LeftButton) {
                                GlobalStates.overviewOpen = false
                                Hyprland.dispatch(`hl.dsp.focus({window = "address:${windowData.address}"})`)
                                event.accepted = true
                            } else if (event.button === Qt.MiddleButton) {
                                Hyprland.dispatch(`hl.dsp.window.close({window = "address:${windowData.address}"})`)
                                event.accepted = true
                            }
                        }

                        StyledToolTip {
                            extraVisibleCondition: false
                            alternativeVisibleCondition: dragArea.containsMouse && !window.Drag.active
                            text: `${windowData?.title}\n[${windowData?.class}] ${windowData?.xwayland ? "[XWayland] " : ""}`
                        }
                    }
                }
            }

            Rectangle { // Focused workspace indicator
                id: focusedWorkspaceIndicator
                property int rowIndex: getWsRow(root.effectiveActiveWorkspaceId)
                property int colIndex: getWsColumn(root.effectiveActiveWorkspaceId)
                x: (root.workspaceImplicitWidth + workspaceSpacing) * colIndex
                y: (root.workspaceImplicitHeight + workspaceSpacing) * rowIndex
                z: root.windowZ
                width: root.workspaceImplicitWidth
                height: root.workspaceImplicitHeight
                color: "transparent"
                property bool workspaceAtLeft: colIndex === 0
                property bool workspaceAtRight: colIndex === Config.options.overview.columns - 1
                property bool workspaceAtTop: rowIndex === 0
                property bool workspaceAtBottom: rowIndex === Config.options.overview.rows - 1
                topLeftRadius: (workspaceAtLeft && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                topRightRadius: (workspaceAtRight && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                bottomLeftRadius: (workspaceAtLeft && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                bottomRightRadius: (workspaceAtRight && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                border.width: 2
                border.color: root.activeBorderColor
                Behavior on x {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                Behavior on y {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                Behavior on topLeftRadius {
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }
                Behavior on topRightRadius {
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }
                Behavior on bottomLeftRadius {
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }
                Behavior on bottomRightRadius {
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }
            }
        }
}
