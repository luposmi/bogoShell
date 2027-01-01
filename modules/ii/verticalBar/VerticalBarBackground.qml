import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * The bar's background, in a layer of its own below the bar. The dotfiles' scroll-limiter plugin draws it in the
 * compositor, in the same frame as the windows and in their color: a frame from here would always come after theirs.
 * What is drawn here shows without the plugin. Its version 1.7 draws only while two workspaces slide past each other.
 */
PanelWindow {
    id: root

    required property Item content // The bar, in a window of the same size
    required property var monitorData
    readonly property bool shown: Config.options.bar.showBackground
    readonly property bool hugging: Config.options.bar.cornerStyle === 0
    readonly property real inset: Config.options.bar.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0

    // Whether the plugin always draws it, and the divider beside the windows as well
    property bool drawnByPlugin: false

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell:verticalBarBackground"
    color: "transparent"
    mask: Region {}
    anchors {
        left: !Config.options.bar.bottom
        right: Config.options.bar.bottom
        top: true
        bottom: true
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
        if (Qt.colorEqual(background, color) && Qt.colorEqual(backgroundAtEdge, color))
            return;
        if (!animated) {
            background = backgroundAtEdge = color;
            return;
        }
        backgroundFade.to = color;
        backgroundFade.start();
    }
    onWantedBackgroundChanged: {
        if (!lastSlide?.y)
            setBackground(wantedBackground, !drawnByPlugin);
    }
    ParallelAnimation {
        id: backgroundFade
        property color to
        readonly property int edgeMs: Config.options.appearance.occupiedTheme.transitionMs * 0.45 // A little ahead of the window
        ColorAnimation {
            target: root
            property: "background"
            to: backgroundFade.to
            duration: backgroundFade.edgeMs / 2
            easing.type: Easing.OutCubic
        }
        ColorAnimation {
            target: root
            property: "backgroundAtEdge"
            to: backgroundFade.to
            duration: backgroundFade.edgeMs
            easing.type: Easing.InOutCubic
        }
    }
    Gradient {
        id: fadeGradient
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: Config.options.bar.bottom ? root.background : root.backgroundAtEdge }
        GradientStop { position: 1; color: Config.options.bar.bottom ? root.backgroundAtEdge : root.background }
    }

    // While two workspaces slide past each other, the bar beside each has the background for it. Nothing is left to
    // fade then.
    readonly property var lastSlide: HyprlandData.workspaceSlides[screen?.name] ?? null
    property string settledFor: "" // The workspace whose background is already here, below the plugin's
    onLastSlideChanged: {
        if (!lastSlide)
            return;
        if (lastSlide.y && !lastSlide.drawn) {
            settledFor = "";
            backgroundFade.stop();
        } else if (!lastSlide.y || lastSlide.active !== settledFor) {
            settledFor = lastSlide.y ? lastSlide.active : "";
            setBackground(backgroundFor(lastSlide.active), false);
        }
    }

    // A slide that the plugin does not draw
    readonly property var slide: lastSlide?.y && !lastSlide.drawn ? lastSlide : null
    // Travel alone should not recompute the coverage of both workspaces.
    readonly property string activeSlideAddress: slide?.active ?? ""
    readonly property string otherSlideAddress: slide?.other ?? ""
    readonly property color slideActive: activeSlideAddress ? backgroundFor(activeSlideAddress) : Appearance.colors.colBarGlass
    readonly property color slideOther: otherSlideAddress ? backgroundFor(otherSlideAddress) : Appearance.colors.colBarGlass
    readonly property color slideTop: slide?.y < 0 ? slideActive : slideOther
    readonly property color slideBottom: slide?.y < 0 ? slideOther : slideActive
    readonly property real slideEdge: !slide ? 0 : slide.y < 0 ? height + slide.y : slide.y
    Gradient {
        id: slideGradient
        // Fit the whole transition between consecutive pixel centres.
        readonly property real halfPixel: 0.5 / root.devicePixelRatio
        function position(offset) {
            return Math.max(0, Math.min(1, (root.slideEdge - root.inset + offset) / Math.max(1, root.height - 2 * root.inset)));
        }
        GradientStop { position: slideGradient.position(-slideGradient.halfPixel); color: root.slideTop }
        GradientStop { position: slideGradient.position(slideGradient.halfPixel); color: root.slideBottom }
    }

    // The divider, without the steps in which the theme fades when a workspace gets its first window
    property color divider: Appearance.colors.colOutlineVariant
    Binding on divider {
        when: Appearance.occupiedThemeBlend === Appearance.occupiedThemeBlendTarget
        value: Appearance.colors.colOutlineVariant
        restoreMode: Binding.RestoreNone
    }

    // What the plugin needs to draw the bar: its shape, and the backgrounds. It knows itself which one a workspace has;
    // version 1.7 has to be told, and takes no notice of the names with an @.
    // Only the monitor's name leaves the bar to this window: the plugin knows neither a floating nor a hidden one.
    readonly property string pluginColors: {
        if (!monitorData)
            return "";
        if (!shown || !hugging || Config.options.bar.autoHide.enable)
            return monitorData.name;
        const empty = String(backgroundFor("\n")); // No workspace has this address
        const addresses = [...new Set(HyprlandData.windowList.map(w => w.workspace?.address).filter(Boolean))].sort();
        return [monitorData.name, Config.options.bar.bottom ? "right" : "left", content.width, Appearance.rounding.screenRounding, empty,
            `@cut=${Appearance.colors.colBarOverWindow}`, `@covered=${Appearance.colors.colBarCovered}`, `@divider=${divider}`,
            ...addresses.map(address => `${address.replace(/ /g, "%20")}=${backgroundFor(address)}`)].join(" ");
    }
    onPluginColorsChanged: sendColors()
    function sendColors() {
        if (!pluginColors)
            return;
        // Colors can fade to a new theme. The plugin does not need every step.
        if (colorSender.running || colorPause.running) {
            colorPause.again = true;
            return;
        }
        colorPause.again = false;
        colorSender.command = ["hyprctl", `scrolllimiter:barcolors ${pluginColors}`];
        colorSender.running = true;
        colorPause.start();
    }
    Process {
        id: colorSender
        stdout: StdioCollector {
            onStreamFinished: root.drawnByPlugin = text.trim() === "drawn"
        }
        onExited: {
            if (colorPause.again && !colorPause.running)
                root.sendColors();
        }
    }
    Timer {
        id: colorPause
        property bool again: false
        interval: 50
        onTriggered: {
            if (again && !colorSender.running)
                root.sendColors();
        }
    }
    Connections {
        target: HyprlandData
        function onBarColorsWanted() {
            root.sendColors();
        }
    }

    // Background shadow
    Loader {
        active: root.shown && Config.options.bar.cornerStyle === 1
        anchors.fill: barBackground
        sourceComponent: StyledRectangularShadow {
            anchors.fill: undefined // The loader's anchors act on this, and this should not have any anchor
            target: barBackground
        }
    }
    Rectangle {
        id: barBackground
        x: root.content.x + root.inset
        y: root.inset
        width: root.content.width - 2 * root.inset
        height: parent.height - 2 * root.inset
        color: root.shown ? root.background : "transparent"
        gradient: !root.shown ? null : root.slide ? slideGradient : backgroundFade.running ? fadeGradient : null
        radius: Config.options.bar.cornerStyle === 1 ? Appearance.rounding.windowRounding : 0
        border.width: Config.options.bar.cornerStyle === 1 ? 1 : 0
        border.color: Appearance.colors.colLayer0Border
    }

    // The concave corners beside it. Their borders are in the bar's window.
    Loader {
        active: root.shown && root.hugging
        x: Config.options.bar.bottom ? barBackground.x - width : barBackground.x + barBackground.width
        width: Appearance.rounding.screenRounding
        height: parent.height
        sourceComponent: Item {
            RoundCorner {
                anchors.top: parent.top
                implicitSize: Appearance.rounding.screenRounding
                color: !root.slide ? root.background : root.slideEdge > height / 2 ? root.slideTop : root.slideBottom
                corner: Config.options.bar.bottom ? RoundCorner.CornerEnum.TopRight : RoundCorner.CornerEnum.TopLeft
            }
            RoundCorner {
                anchors.bottom: parent.bottom
                implicitSize: Appearance.rounding.screenRounding
                color: !root.slide ? root.background : root.slideEdge > root.height - height / 2 ? root.slideTop : root.slideBottom
                corner: Config.options.bar.bottom ? RoundCorner.CornerEnum.BottomRight : RoundCorner.CornerEnum.BottomLeft
            }
        }
    }
}
