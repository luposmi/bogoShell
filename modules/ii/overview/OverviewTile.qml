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
import Quickshell.Widgets

// One workspace in the overview. Scrolling workspaces are wider than the screen, so the tile
// shows the whole strip at the overview's scale, clips it and scrolls sideways. A frame marks
// the part that is on screen and badges count the windows scrolled out of view.
Rectangle {
    id: tile
    required property int workspaceId
    required property Item overview

    readonly property var windows: (HyprlandData.windowList ?? []).filter(w => w?.workspace?.id === tile.workspaceId)
    readonly property bool isActive: overview.effectiveActiveWorkspaceId === workspaceId
    property bool hoveredWhileDragging: false

    // Horizontal extent of the workspace in logical pixels, relative to the screen area's left edge
    readonly property var extent: {
        let minX = 0;
        let maxX = overview.areaWidth;
        for (const w of tile.windows) {
            const r = overview.windowRect(w);
            minX = Math.min(minX, r.x);
            maxX = Math.max(maxX, r.x + r.w);
        }
        return { minX: minX, maxX: maxX };
    }
    // Only workspaces wider than the screen get a wide tile; the others are small screen-shaped tiles
    readonly property bool wide: overview.isWide(workspaceId)
    readonly property real contentScale: wide ? overview.scale : overview.smallTileWidth / overview.areaWidth
    readonly property real frameWidth: overview.areaWidth * contentScale
    readonly property real stripWidth: (extent.maxX - extent.minX) * contentScale
    readonly property bool scrollable: stripWidth > width + 1
    // Content x of the screen area's left edge. A strip narrower than the tile is centred.
    readonly property real originX: Math.max(0, (width - stripWidth) / 2) - extent.minX * contentScale
    readonly property alias contentX: flick.contentX
    readonly property alias contentItem: flick.contentItem

    readonly property int hiddenLeft: countHidden(-1)
    readonly property int hiddenRight: countHidden(1)

    function countHidden(side) {
        let count = 0;
        for (const w of tile.windows) {
            const r = overview.windowRect(w);
            const x0 = originX + r.x * contentScale;
            const x1 = x0 + r.w * contentScale;
            if (side < 0 ? x1 <= flick.contentX + 2 : x0 >= flick.contentX + width - 2)
                count++;
        }
        return count;
    }

    function scrollTo(x, animate) {
        const target = Math.max(0, Math.min(x, flick.contentWidth - width));
        scrollAnimation.stop();
        if (animate && Math.abs(target - flick.contentX) > 1) {
            scrollAnimation.to = target;
            scrollAnimation.start();
        } else {
            flick.contentX = target;
        }
    }
    function scrollBy(dx) {
        scrollTo((scrollAnimation.running ? scrollAnimation.to : flick.contentX) + dx, false);
    }
    function centerOnScreenFrame(animate) {
        scrollTo(originX + tile.frameWidth / 2 - width / 2, animate);
    }
    // Scroll the least distance that shows a window (logical rect), centring it if it is wider than the tile
    function reveal(rect, animate) {
        const x0 = originX + rect.x * contentScale;
        const x1 = x0 + rect.w * contentScale;
        const margin = 8;
        if (x1 - x0 > width - 2 * margin)
            scrollTo((x0 + x1) / 2 - width / 2, animate);
        else if (x0 < flick.contentX + margin)
            scrollTo(x0 - margin, animate);
        else if (x1 > flick.contentX + width - margin)
            scrollTo(x1 - width + margin, animate);
    }

    // Start on the screen frame, also when the window list arrives after the tile
    property bool positioned: false
    function positionOnce() {
        if (positioned || windows.length === 0)
            return;
        positioned = true;
        centerOnScreenFrame(false);
    }
    onWidthChanged: scrollTo(flick.contentX, false)
    onStripWidthChanged: {
        scrollTo(flick.contentX, false);
        positionOnce();
    }
    Component.onCompleted: positionOnce()

    radius: overview.tileRadius
    color: hoveredWhileDragging ? ColorUtils.mix(ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLowest, 0.55), Appearance.colors.colLayer1Hover, 0.25)
        : ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLowest, 0.55)

    // Clicking empty space switches to the workspace
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onClicked: {
            GlobalStates.overviewOpen = false;
            Hyprland.dispatch(`hl.dsp.focus({ workspace = ${tile.workspaceId} })`);
        }
    }

    StyledText { // Empty workspaces show their number large
        anchors.centerIn: parent
        visible: tile.windows.length === 0
        text: tile.workspaceId
        font {
            pixelSize: Math.round(overview.workspaceNumberSize * tile.contentScale) || 1 // NaN until the monitor data arrived
            weight: Font.DemiBold
            family: Appearance.font.family.expressive
        }
        color: Appearance.colors.colOnLayer1
    }

    // Clip with the tile's rounded corners: a plain clip is rectangular, so windows scrolled
    // against the tile's edge would poke out past its rounded corners
    ClippingRectangle {
        anchors.fill: parent
        radius: tile.radius
        color: "transparent"

        Flickable {
            id: flick
            anchors.fill: parent
            interactive: false // Scrolling by wheel and keyboard; mouse drags move windows
            contentWidth: Math.max(width, tile.stripWidth)
            contentHeight: height

            NumberAnimation {
                id: scrollAnimation
                target: flick
                property: "contentX"
                duration: 200
                easing.type: Easing.OutCubic
            }

            Rectangle { // The part of the workspace that is on screen
                x: tile.originX
                width: tile.frameWidth
                height: tile.height
                visible: tile.wide
                z: 10 // Drawn over the windows: only the border shows
                color: "transparent"
                radius: Appearance.rounding.small
                border.width: 2
                border.color: ColorUtils.transparentize(Appearance.colors.colSecondary, 0.35)
            }

            Repeater {
                model: ScriptModel {
                    values: ToplevelManager.toplevels.values.filter(t => overview.windowByAddress[`0x${t.HyprlandToplevel?.address}`]?.workspace?.id === tile.workspaceId)
                }
                delegate: OverviewWindow {
                    id: window
                    required property var modelData
                    readonly property string address: `0x${modelData.HyprlandToplevel.address}`
                    toplevel: modelData
                    windowData: overview.windowByAddress[address]
                    monitorData: HyprlandData.monitors.find(m => m.id == windowData?.monitor) ?? overview.monitorData
                    widgetMonitor: overview.monitorData
                    scale: tile.contentScale
                    xOffset: tile.originX
                    selected: address === overview.selectedWindowAddress
                    opacity: overview.draggingAddress === address ? 0.3 : (windowData?.monitor == widgetMonitorId ? 0.8 : 0.4)
                    topLeftRadius: Appearance.rounding.small
                    topRightRadius: Appearance.rounding.small
                    bottomLeftRadius: Appearance.rounding.small
                    bottomRightRadius: Appearance.rounding.small
                    z: (windowData?.floating ? 1 : 0) + (windowData?.fullscreen ? 2 : 0)

                    MouseArea {
                        id: dragArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: window.hovered = true
                        onExited: window.hovered = false
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        drag.target: overview.dragProxy
                        onPressed: mouse => {
                            if (mouse.button === Qt.LeftButton)
                                overview.prepareDrag(window, tile.workspaceId, mouse.x, mouse.y);
                            window.pressed = true;
                        }
                        onPositionChanged: {
                            if (drag.active && !overview.dragProxy.Drag.active)
                                overview.startDrag();
                        }
                        onReleased: {
                            window.pressed = false;
                            overview.finishDrag();
                        }
                        onClicked: event => {
                            if (!window.windowData)
                                return;
                            if (event.button === Qt.LeftButton) {
                                overview.focusWindow(window.address);
                            } else if (event.button === Qt.MiddleButton) {
                                Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${window.address}" })`);
                            }
                            event.accepted = true;
                        }

                        StyledToolTip {
                            extraVisibleCondition: false
                            alternativeVisibleCondition: dragArea.containsMouse && !overview.dragProxy.Drag.active
                            text: `${window.windowData?.title}\n[${window.windowData?.class}] ${window.windowData?.xwayland ? "[XWayland] " : ""}`
                        }
                    }
                }
            }
        }
    }

    Rectangle { // Workspace number
        anchors {
            top: parent.top
            left: parent.left
            margins: 6
        }
        visible: tile.windows.length > 0
        implicitWidth: Math.max(implicitHeight, numberText.implicitWidth + 12)
        implicitHeight: numberText.implicitHeight + 4
        radius: height / 2
        color: tile.isActive ? Appearance.colors.colSecondaryContainer : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.15)
        StyledText {
            id: numberText
            anchors.centerIn: parent
            text: tile.workspaceId
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.DemiBold
            color: tile.isActive ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
        }
    }

    component HiddenBadge: Rectangle {
        id: badge
        required property int side
        required property int count
        anchors.verticalCenter: parent.verticalCenter
        visible: count > 0
        implicitWidth: badgeText.implicitWidth + 14
        implicitHeight: badgeText.implicitHeight + 6
        radius: height / 2
        color: badgeArea.containsMouse ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colSecondaryContainer
        StyledText {
            id: badgeText
            anchors.centerIn: parent
            text: badge.side < 0 ? `‹ ${badge.count}` : `${badge.count} ›`
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.DemiBold
            color: Appearance.colors.colOnSecondaryContainer
        }
        MouseArea {
            id: badgeArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: tile.scrollTo(flick.contentX + badge.side * tile.frameWidth, true)
        }
    }
    HiddenBadge {
        side: -1
        count: tile.hiddenLeft
        anchors.left: parent.left
        anchors.leftMargin: 6
    }
    HiddenBadge {
        side: 1
        count: tile.hiddenRight
        anchors.right: parent.right
        anchors.rightMargin: 6
    }

    Rectangle { // Border: active workspace, drop target while dragging, else a thin outline
        readonly property bool emphasized: tile.hoveredWhileDragging || tile.isActive
        anchors.fill: parent
        z: 2 // Above the clipped content
        color: "transparent"
        radius: tile.radius
        border.width: emphasized ? 2 : 1
        border.color: tile.hoveredWhileDragging ? Appearance.colors.colLayer2Hover
            : tile.isActive ? overview.activeBorderColor
            : Appearance.m3colors.m3outlineVariant
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            const step = d => d / 120 * 80;
            let dx = event.pixelDelta.x !== 0 ? event.pixelDelta.x : step(event.angleDelta.x);
            let dy = event.pixelDelta.y !== 0 ? event.pixelDelta.y : step(event.angleDelta.y);
            if (event.modifiers & Qt.ShiftModifier)
                [dx, dy] = [dy, dx];
            // Sideways motion scrolls the tile; vertical motion scrolls the overview while it overflows
            if (dx !== 0)
                tile.scrollBy(-dx);
            if (dy !== 0) {
                if (overview.overflowing)
                    overview.scrollTilesBy(-dy);
                else
                    tile.scrollBy(-dy);
            }
        }
    }

    // Dragged windows: highlight the target and scroll the tile while held near an edge
    property real dragX: -1
    DropArea {
        anchors.fill: parent
        onEntered: {
            overview.draggingTargetWorkspace = tile.workspaceId;
            tile.hoveredWhileDragging = overview.draggingFromWorkspace !== tile.workspaceId;
        }
        onPositionChanged: drag => tile.dragX = drag.x
        onExited: {
            tile.hoveredWhileDragging = false;
            tile.dragX = -1;
            if (overview.draggingTargetWorkspace === tile.workspaceId)
                overview.draggingTargetWorkspace = -1;
        }
    }
    Timer {
        interval: 16
        repeat: true
        running: tile.dragX >= 0 && tile.scrollable
        onTriggered: {
            const edge = 48;
            if (tile.dragX < edge)
                tile.scrollBy(-12);
            else if (tile.dragX > tile.width - edge)
                tile.scrollBy(12);
        }
    }
}
