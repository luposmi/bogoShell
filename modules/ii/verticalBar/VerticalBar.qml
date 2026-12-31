import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Scope {
    id: bar
    property bool showBarBackground: Config.options.bar.showBackground
    signal updatesRefreshRequested()

    Variants {
        // For each monitor
        model: {
            const screens = Quickshell.screens;
            const list = Config.options.bar.screenList;
            if (!list || list.length === 0)
                return screens;
            return screens.filter(screen => list.includes(screen.name));
        }
        LazyLoader {
            id: barLoader
            active: GlobalStates.barOpen && !GlobalStates.screenLocked
            required property ShellScreen modelData
            component: PanelWindow { // Bar window
                id: barRoot
                screen: barLoader.modelData

                property var brightnessMonitor: Brightness.getMonitorForScreen(barLoader.modelData)
                readonly property HyprlandMonitor hyprMonitor: Hyprland.monitorFor(barLoader.modelData)
                readonly property var monitorData: HyprlandData.monitors.find(m => m.name === barLoader.modelData?.name)
                readonly property string activeAddress: {
                    const raw = ToplevelManager.activeToplevel?.HyprlandToplevel?.address ?? Hyprland.activeToplevel?.address ?? "";
                    if (!raw) return "";
                    const s = String(raw).toLowerCase();
                    return s.startsWith("0x") ? s : `0x${s}`;
                }

                function backgroundFor(workspace) {
                    return HyprlandData.barCutsWindow(monitorData, Config.options.bar.bottom, workspace) ? Appearance.colors.colBarOverWindow
                        : HyprlandData.wallpaperVisible(monitorData, workspace) ? Appearance.colors.colBarGlass : Appearance.colors.colBarCovered;
                }
                readonly property color wantedBackground: backgroundFor(undefined)
                // The side beside the windows changes along with them, and the one at the screen's edge follows
                property color background: Appearance.colors.colBarGlass
                property color backgroundAtEdge: Appearance.colors.colBarGlass
                function setBackground(color, animated) {
                    backgroundFade.stop();
                    if (!animated) {
                        background = backgroundAtEdge = color;
                        return;
                    }
                    backgroundFade.to = color;
                    backgroundFade.start();
                }
                onWantedBackgroundChanged: {
                    if (!slide)
                        setBackground(wantedBackground, true);
                }
                ParallelAnimation {
                    id: backgroundFade
                    property color to
                    readonly property int edgeMs: Config.options.appearance.occupiedTheme.transitionMs * 0.45 // A little ahead of the window
                    ColorAnimation {
                        target: barRoot
                        property: "background"
                        to: backgroundFade.to
                        duration: backgroundFade.edgeMs / 2
                        easing.type: Easing.OutCubic
                    }
                    ColorAnimation {
                        target: barRoot
                        property: "backgroundAtEdge"
                        to: backgroundFade.to
                        duration: backgroundFade.edgeMs
                        easing.type: Easing.InOutCubic
                    }
                }
                Gradient {
                    id: fadeGradient
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Config.options.bar.bottom ? barRoot.background : barRoot.backgroundAtEdge }
                    GradientStop { position: 1; color: Config.options.bar.bottom ? barRoot.backgroundAtEdge : barRoot.background }
                }

                // While two workspaces slide past each other, the bar beside each has the background for it. Nothing
                // is left to fade then.
                readonly property var lastSlide: HyprlandData.workspaceSlides[barLoader.modelData?.name] ?? null
                readonly property var slide: lastSlide?.y ? lastSlide : null
                readonly property color slideActive: slide ? backgroundFor(slide.active) : background
                readonly property color slideOther: slide ? backgroundFor(slide.other) : background
                readonly property color slideTop: slide?.y < 0 ? slideActive : slideOther
                readonly property color slideBottom: slide?.y < 0 ? slideOther : slideActive
                readonly property real slideEdge: !slide ? 0 : slide.y < 0 ? height + slide.y : slide.y
                readonly property real slideSoftness: Math.max(0, Math.min(24, slideEdge, height - slideEdge)) // Half of the edge
                onLastSlideChanged: {
                    if (lastSlide)
                        setBackground(backgroundFor(lastSlide.active), false);
                }
                Gradient {
                    id: slideGradient
                    GradientStop { position: 0; color: barRoot.slideTop }
                    GradientStop { position: Math.max(0, barRoot.slideEdge - barRoot.slideSoftness) / barRoot.height; color: barRoot.slideTop }
                    GradientStop { position: Math.min(1, (barRoot.slideEdge + barRoot.slideSoftness) / barRoot.height); color: barRoot.slideBottom }
                    GradientStop { position: 1; color: barRoot.slideBottom }
                }

                function cornerBorderState(isTop) {
                    const wsId = hyprMonitor?.activeWorkspace?.id;
                    if (!wsId) return "none";
                    const tiled = (HyprlandData.windowList ?? []).filter(w => w && w.mapped && !w.hidden && !w.floating && w.workspace?.id === wsId);
                    if (tiled.length <= 1) return "none";
                    if (tiled.some(w => (w.fullscreen ?? 0) > 0)) return "none";

                    const monX = monitorData?.x ?? 0;
                    const monY = monitorData?.y ?? 0;
                    const monW = monitorData?.width ?? (barLoader.modelData?.width ?? 0);
                    const monH = monitorData?.height ?? (barLoader.modelData?.height ?? 0);
                    const res = monitorData?.reserved ?? [0, 0, 0, 0];
                    const isRightBar = Config.options.bar.bottom;
                    const edgeX = isRightBar ? (monX + monW - res[2]) : (monX + res[0]);
                    const edgeY = isTop ? (monY + res[1]) : (monY + monH - res[3]);

                    const win = tiled.find(w => {
                        const touchesX = isRightBar
                            ? Math.abs((w.at[0] + w.size[0]) - edgeX) <= 6
                            : Math.abs(w.at[0] - edgeX) <= 6;
                        const touchesY = isTop
                            ? Math.abs(w.at[1] - edgeY) <= 6
                            : Math.abs((w.at[1] + w.size[1]) - edgeY) <= 6;
                        return touchesX && touchesY;
                    });
                    if (!win) return "none";
                    const isActive = activeAddress ? ((win.address ?? "").toLowerCase() === activeAddress) : (win.focusHistoryID === 0);
                    return isActive ? "active" : "inactive";
                }

                readonly property string topCornerBorderState: {
                    void HyprlandData.windowList;
                    void HyprlandData.monitors;
                    void hyprMonitor?.activeWorkspace?.id;
                    void activeAddress;
                    return cornerBorderState(true);
                }
                readonly property string bottomCornerBorderState: {
                    void HyprlandData.windowList;
                    void HyprlandData.monitors;
                    void hyprMonitor?.activeWorkspace?.id;
                    void activeAddress;
                    return cornerBorderState(false);
                }
                
                Timer {
                    id: showBarTimer
                    interval: (Config?.options.bar.autoHide.showWhenPressingSuper.delay ?? 100)
                    repeat: false
                    onTriggered: {
                        barRoot.superShow = true
                    }
                }
                Connections {
                    target: GlobalStates
                    function onSuperDownChanged() {
                        if (!Config?.options.bar.autoHide.showWhenPressingSuper.enable) return;
                        if (GlobalStates.superDown) showBarTimer.restart();
                        else {
                            showBarTimer.stop();
                            barRoot.superShow = false;
                        }
                    }
                }
                property bool superShow: false
                property bool mustShow: hoverRegion.containsMouse || superShow
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: (Config?.options.bar.autoHide.enable && (!mustShow || !Config?.options.bar.autoHide.pushWindows)) ? 0 :
                    Appearance.sizes.baseVerticalBarWidth + (Config.options.bar.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0)
                WlrLayershell.namespace: "quickshell:verticalBar"
                // WlrLayershell.layer: WlrLayer.Overlay // TODO enable this when bar can hide when fullscreen
                implicitWidth: Appearance.sizes.verticalBarWidth + Appearance.rounding.screenRounding
                mask: Region {
                    item: hoverMaskRegion
                }
                color: "transparent"

                // Positioning
                anchors {
                    left: !Config.options.bar.bottom
                    right: Config.options.bar.bottom
                    top: true
                    bottom: true
                }

                // Include in focus grab
                Component.onCompleted: {
                    GlobalFocusGrab.addPersistent(barRoot);
                }
                Component.onDestruction: {
                    GlobalFocusGrab.removePersistent(barRoot);
                }

                MouseArea  {
                    id: hoverRegion
                    hoverEnabled: true
                    anchors.fill: parent

                    Item {
                        id: hoverMaskRegion
                        anchors {
                            fill: barContent
                            leftMargin: -Config.options.bar.autoHide.hoverRegionWidth
                            rightMargin: -Config.options.bar.autoHide.hoverRegionWidth
                        }
                    }

                    VerticalBarContent {
                        id: barContent
                        background: barRoot.background
                        backgroundGradient: barRoot.slide ? slideGradient : backgroundFade.running ? fadeGradient : null

                        Connections {
                            target: bar
                            function onUpdatesRefreshRequested() {
                                barContent.refreshUpdates();
                            }
                        }
                        
                        implicitWidth: Appearance.sizes.verticalBarWidth
                        anchors {
                            top: parent.top
                            bottom: parent.bottom
                            left: parent.left
                            right: undefined
                            leftMargin: (Config?.options.bar.autoHide.enable && !mustShow) ? -Appearance.sizes.verticalBarWidth : 0
                            rightMargin: 0
                        }
                        Behavior on anchors.leftMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on anchors.rightMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }

                        states: State {
                            name: "right"
                            when: Config.options.bar.bottom
                            AnchorChanges {
                                target: barContent
                                anchors {
                                    top: parent.top
                                    bottom: parent.bottom
                                    left: undefined
                                    right: parent.right
                                }
                            }
                            PropertyChanges {
                                target: barContent
                                anchors.topMargin: 0
                                anchors.rightMargin: (Config?.options.bar.autoHide.enable && !mustShow) ? -Appearance.sizes.barHeight : 0
                            }
                        }
                    }

                    // Round decorators
                    Loader {
                        id: roundDecorators
                        anchors {
                            top: parent.top
                            bottom: parent.bottom
                            left: barContent.right
                            right: undefined
                        }
                        width: Appearance.rounding.screenRounding
                        active: showBarBackground && Config.options.bar.cornerStyle === 0 // Hug

                        states: State {
                            name: "right"
                            when: Config.options.bar.bottom
                            AnchorChanges {
                                target: roundDecorators
                                anchors {
                                    top: parent.top
                                    bottom: parent.bottom
                                    left: undefined
                                    right: barContent.left
                                }
                            }
                        }

                        sourceComponent: Item {
                            implicitHeight: Appearance.rounding.screenRounding
                            RoundCorner {
                                id: topCorner
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    top: parent.top
                                }

                                implicitSize: Appearance.rounding.screenRounding
                                color: !showBarBackground ? "transparent" : !barRoot.slide ? barRoot.background : barRoot.slideEdge > height / 2 ? barRoot.slideTop : barRoot.slideBottom
                                borderWidth: !showBarBackground ? 0 : (barRoot.topCornerBorderState !== "none" ? 2 : 1)
                                borderColor: barRoot.topCornerBorderState === "active"
                                    ? Appearance.m3colors.m3outline
                                    : barRoot.topCornerBorderState === "inactive"
                                        ? Appearance.m3colors.m3surfaceContainerHighest
                                        : Appearance.colors.colOutlineVariant

                                corner: RoundCorner.CornerEnum.TopLeft
                                states: State {
                                    name: "bottom"
                                    when: Config.options.bar.bottom
                                    PropertyChanges {
                                        topCorner.corner: RoundCorner.CornerEnum.TopRight
                                    }
                                }
                            }
                            RoundCorner {
                                id: bottomCorner
                                anchors {
                                    bottom: parent.bottom
                                    left: !Config.options.bar.bottom ? parent.left : undefined
                                    right: Config.options.bar.bottom ? parent.right : undefined
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: !showBarBackground ? "transparent" : !barRoot.slide ? barRoot.background : barRoot.slideEdge > barRoot.height - height / 2 ? barRoot.slideTop : barRoot.slideBottom
                                borderWidth: !showBarBackground ? 0 : (barRoot.bottomCornerBorderState !== "none" ? 2 : 1)
                                borderColor: barRoot.bottomCornerBorderState === "active"
                                    ? Appearance.m3colors.m3outline
                                    : barRoot.bottomCornerBorderState === "inactive"
                                        ? Appearance.m3colors.m3surfaceContainerHighest
                                        : Appearance.colors.colOutlineVariant

                                corner: RoundCorner.CornerEnum.BottomLeft
                                states: State {
                                    name: "bottom"
                                    when: Config.options.bar.bottom
                                    PropertyChanges {
                                        bottomCorner.corner: RoundCorner.CornerEnum.BottomRight
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: refreshCornersTimer
        interval: 60
        repeat: false
        onTriggered: HyprlandData.updateWindowList()
    }

    IpcHandler {
        target: "bar"

        function toggle(): void {
            GlobalStates.barOpen = !GlobalStates.barOpen
        }

        function close(): void {
            GlobalStates.barOpen = false
        }

        function open(): void {
            GlobalStates.barOpen = true
        }

        function refreshCorners(): void {
            HyprlandData.updateWindowList()
            refreshCornersTimer.restart()
        }

        function refreshUpdates(): void {
            bar.updatesRefreshRequested()
        }
    }

    GlobalShortcut {
        name: "barToggle"
        description: "Toggles bar on press"

        onPressed: {
            GlobalStates.barOpen = !GlobalStates.barOpen;
        }
    }

    GlobalShortcut {
        name: "barOpen"
        description: "Opens bar on press"

        onPressed: {
            GlobalStates.barOpen = true;
        }
    }

    GlobalShortcut {
        name: "barClose"
        description: "Closes bar on press"

        onPressed: {
            GlobalStates.barOpen = false;
        }
    }
}
