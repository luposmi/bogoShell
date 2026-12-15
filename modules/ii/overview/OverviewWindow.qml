pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

Item { // Window
    id: root
    property var toplevel
    property var windowData
    property var monitorData
    property var scale
    property bool restrictToWorkspace: true
    property real widthRatio: {
        const widgetWidth = widgetMonitor.transform & 1 ? widgetMonitor.height : widgetMonitor.width;
        const monitorWidth = monitorData.transform & 1 ? monitorData.height : monitorData.width;
        return (widgetWidth * monitorData.scale) / (monitorWidth * widgetMonitor.scale);
    }
    property real heightRatio: {
        const widgetHeight = widgetMonitor.transform & 1 ? widgetMonitor.width : widgetMonitor.height;
        const monitorHeight = monitorData.transform & 1 ? monitorData.width : monitorData.height;
        return (widgetHeight * monitorData.scale) / (monitorHeight * widgetMonitor.scale);
    }
    // Not clamped: windows of a scrolling workspace lie left and right of the screen, and the tile scrolls to them
    property real initX: (windowData?.at[0] - (monitorData?.x ?? 0) - monitorData?.reserved[0]) * widthRatio * root.scale + xOffset
    property real initY: (windowData?.at[1] - (monitorData?.y ?? 0) - monitorData?.reserved[1]) * heightRatio * root.scale + yOffset
    property real xOffset: 0
    property real yOffset: 0
    property var widgetMonitor
    property int widgetMonitorId: widgetMonitor.id

    property var targetWindowWidth: windowData?.size[0] * scale * widthRatio
    property var targetWindowHeight: windowData?.size[1] * scale * heightRatio
    property bool hovered: false
    property bool pressed: false
    property bool selected: false

    property bool centerIcons: Config.options.overview.centerIcons
    property real iconGapRatio: 0.06
    property real iconToWindowRatio: centerIcons ? 0.35 : 0.15
    property real xwaylandIndicatorToIconRatio: 0.35
    property real iconToWindowRatioCompact: 0.6
    property string iconPath: Quickshell.iconPath(AppSearch.guessIcon(windowData?.class), "image-missing")
    property bool compactMode: Appearance.font.pixelSize.smaller * 4 > targetWindowHeight || Appearance.font.pixelSize.smaller * 4 > targetWindowWidth

    property bool indicateXWayland: windowData?.xwayland ?? false

    x: initX
    y: initY
    width: targetWindowWidth
    height: targetWindowHeight
    opacity: windowData.monitor == widgetMonitorId ? 0.8 : 0.4

    property real topLeftRadius
    property real topRightRadius
    property real bottomLeftRadius
    property real bottomRightRadius

    layer.enabled: true
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.width
            height: root.height
            topLeftRadius: root.topLeftRadius
            topRightRadius: root.topRightRadius
            bottomRightRadius: root.bottomRightRadius
            bottomLeftRadius: root.bottomLeftRadius
        }
    }

    Behavior on x {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on y {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on width {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }
    Behavior on height {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }

    property int activeSlot: 0
    property bool swapping: false
    property string lastLayoutKey: ""
    readonly property string layoutKey: windowData ? `${windowData.monitor ?? -1}:${windowData.workspace?.id ?? -1}:${windowData.size?.[0] ?? 0}x${windowData.size?.[1] ?? 0}` : ""
    onLayoutKeyChanged: {
        if (!layoutKey) return;
        if (lastLayoutKey === "") {
            lastLayoutKey = layoutKey;
            return;
        }
        if (layoutKey !== lastLayoutKey) {
            lastLayoutKey = layoutKey;
            if (GlobalStates.overviewOpen)
                previewResetDelayTimer.restart();
        }
    }

    function startPreviewSwap() {
        if (!GlobalStates.overviewOpen || !root.toplevel)
            return;
        if (root.swapping) {
            // Cancel stale in-flight swap and re-arm on next tick
            root.swapping = false;
            swapFallbackTimer.stop();
            Qt.callLater(() => {
                if (root && GlobalStates.overviewOpen)
                    root.startPreviewSwap();
            });
            return;
        }
        root.swapping = true;
        swapFallbackTimer.restart();
    }

    function finishSwap() {
        if (!root.swapping)
            return;
        swapFallbackTimer.stop();
        root.activeSlot = 1 - root.activeSlot;
        root.swapping = false;
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (!GlobalStates.overviewOpen) {
                previewResetDelayTimer.stop();
                swapFallbackTimer.stop();
                root.swapping = false;
            }
        }
    }

    // Wait for Hyprland's move/resize animation to settle, then warm up the standby ScreencopyView before swapping
    Timer {
        id: previewResetDelayTimer
        interval: 220
        repeat: false
        onTriggered: root.startPreviewSwap()
    }

    // Fallback in case a window is not producing frames (e.g. minimized/hidden)
    Timer {
        id: swapFallbackTimer
        interval: 300
        repeat: false
        onTriggered: root.finishSwap()
    }

    // Windows Hyprland does not render (e.g. columns scrolled off screen) give no picture:
    // a dark card keeps them recognisable as windows
    readonly property bool hasPreview: (root.activeSlot === 0 ? previewSlotA.item?.hasContent : previewSlotB.item?.hasContent) ?? false
    Rectangle {
        anchors.fill: parent
        visible: !root.hasPreview
        color: ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLowest, "black", 0.45)
        border.width: 1
        border.color: Appearance.m3colors.m3outlineVariant
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomRightRadius: root.bottomRightRadius
        bottomLeftRadius: root.bottomLeftRadius
    }

    Item {
        id: previewContainer
        anchors.fill: parent

        Loader {
            id: previewSlotA
            anchors.fill: parent
            readonly property bool isActiveSlot: root.activeSlot === 0
            z: isActiveSlot ? 1 : 0
            opacity: isActiveSlot ? 1 : 0.001
            active: GlobalStates.overviewOpen && (isActiveSlot || root.swapping)
            onLoaded: {
                if (!isActiveSlot && root.swapping && item?.hasContent) {
                    Qt.callLater(() => {
                        if (root && root.swapping && root.activeSlot === 1)
                            root.finishSwap();
                    });
                }
            }
            sourceComponent: ScreencopyView {
                anchors.fill: parent
                captureSource: root.toplevel
                live: true
                onHasContentChanged: {
                    if (hasContent && root.swapping && root.activeSlot === 1) {
                        Qt.callLater(() => {
                            if (root && root.swapping && root.activeSlot === 1)
                                root.finishSwap();
                        });
                    }
                }
            }
        }

        Loader {
            id: previewSlotB
            anchors.fill: parent
            readonly property bool isActiveSlot: root.activeSlot === 1
            z: isActiveSlot ? 1 : 0
            opacity: isActiveSlot ? 1 : 0.001
            active: GlobalStates.overviewOpen && (isActiveSlot || root.swapping)
            onLoaded: {
                if (!isActiveSlot && root.swapping && item?.hasContent) {
                    Qt.callLater(() => {
                        if (root && root.swapping && root.activeSlot === 0)
                            root.finishSwap();
                    });
                }
            }
            sourceComponent: ScreencopyView {
                anchors.fill: parent
                captureSource: root.toplevel
                live: true
                onHasContentChanged: {
                    if (hasContent && root.swapping && root.activeSlot === 0) {
                        Qt.callLater(() => {
                            if (root && root.swapping && root.activeSlot === 0)
                                root.finishSwap();
                        });
                    }
                }
            }
        }
    }

    // Color overlay for interactions
    Rectangle {
        anchors.fill: parent
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomRightRadius: root.bottomRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        color: pressed ? ColorUtils.transparentize(Appearance.colors.colLayer2Active, 0.5) :
            selected ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.82) :
            hovered ? ColorUtils.transparentize(Appearance.colors.colLayer2Hover, 0.7) :
            ColorUtils.transparentize(Appearance.colors.colLayer2)
        border.color: selected ? Appearance.colors.colPrimaryContainer : ColorUtils.transparentize(Appearance.m3colors.m3outline, 0.88)
        border.width: selected ? 3 : 1
    }

    StyledImage {
        id: windowIcon
        property real baseSize: Math.min(root.targetWindowWidth, root.targetWindowHeight)
        anchors {
            top: root.centerIcons ? undefined : parent.top
            left: root.centerIcons ? undefined : parent.left
            centerIn: root.centerIcons ? parent : undefined
            margins: baseSize * root.iconGapRatio
        }
        property var iconSize: {
            return baseSize * (root.compactMode ? root.iconToWindowRatioCompact : root.iconToWindowRatio);
        }
        mipmap: true
        Layout.alignment: Qt.AlignHCenter
        source: root.iconPath
        width: iconSize
        height: iconSize

        Behavior on width {
            animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
        }
        Behavior on height {
            animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
        }
    }
}
