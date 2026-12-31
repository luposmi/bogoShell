pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

/**
 * Automatically reloads generated material colors.
 * It is necessary to run reapplyTheme() on startup because Singletons are lazily loaded.
 */
Singleton {
    id: root
    property string filePath: Directories.generatedMaterialThemePath
    property var baseThemeMap: ({})
    property var customOccupiedMap: ({})

    // Background and neutral surface tokens neutralized when a window occupies
    // the active workspace (accent tokens like primary/secondary/tertiary and the small text in
    // m3onSurfaceVariant stay intact).
    readonly property var backgroundColorKeys: [
        "m3background",
        "m3surface",
        "m3surfaceDim",
        "m3surfaceBright",
        "m3surfaceContainerLowest",
        "m3surfaceContainerLow",
        "m3surfaceContainer",
        "m3surfaceContainerHigh",
        "m3surfaceContainerHighest",
        "m3surfaceVariant",
        "m3outline",
        "m3outlineVariant",
        "m3inverseSurface",
        "m3inverseOnSurface",
        "m3onBackground",
        "m3onSurface"
    ]

    readonly property string occupiedMode: Config.options?.appearance?.occupiedTheme?.mode ?? "neutralizeBackground"
    readonly property string occupiedPalettePath: String(Config.options?.appearance?.occupiedTheme?.palettePath ?? "").replace(/^\s+|\s+$/g, "")

    readonly property bool activeWorkspaceOccupied: {
        const focusedName = Hyprland.focusedMonitor?.name ?? "";
        const activeWsId = Hyprland.focusedMonitor?.activeWorkspace?.id
            ?? HyprlandData.activeWorkspace?.id
            ?? -1;
        const clients = HyprlandData.windowList || [];
        const hasRegular = activeWsId !== -1 && clients.some(win =>
            win && win.workspace && win.workspace.id === activeWsId
            && win.mapped !== false && !win.hidden
        );
        if (hasRegular)
            return true;
        const monInfo = (HyprlandData.monitors || []).find(m => m && m.name === focusedName) || null;
        const specialWsId = monInfo?.specialWorkspace?.id ?? 0;
        return specialWsId !== 0 && clients.some(win =>
            win && win.workspace && win.workspace.id === specialWsId
            && win.mapped !== false && !win.hidden
        );
    }

    readonly property real desiredOccupiedBlend: {
        const cfg = Config.options?.appearance?.occupiedTheme;
        if (!(cfg?.enable ?? true))
            return 0;
        if (!root.activeWorkspaceOccupied)
            return 0;
        const s = Number(cfg?.strength ?? 1.0);
        return isNaN(s) ? 1.0 : Math.max(0, Math.min(1, s));
    }

    Binding {
        target: Appearance
        property: "occupiedThemeBlendTarget"
        value: root.desiredOccupiedBlend
    }

    onOccupiedModeChanged: root.rebuildOccupiedColors()
    onOccupiedPalettePathChanged: {
        if (!root.occupiedPalettePath) {
            root.customOccupiedMap = ({});
            root.rebuildOccupiedColors();
        }
    }

    function normalizeThemeJson(fileContent) {
        const text = String(fileContent || "").replace(/^\s+|\s+$/g, "");
        if (!text)
            return null;
        const json = JSON.parse(text);
        const map = {};
        for (const key in json) {
            if (!json.hasOwnProperty(key))
                continue;
            let normalizedKey = key;
            if (!/^m3[A-Z]/.test(key) && !/^term\d+$/.test(key)) {
                const camelCaseKey = key.replace(/_([a-z])/g, g => g[1].toUpperCase());
                normalizedKey = `m3${camelCaseKey}`;
            }
            map[normalizedKey] = json[key];
        }
        return map;
    }

    function neutralizeColor(colorValue) {
        const c = Qt.color(colorValue);
        return Qt.hsla(0, 0, c.hslLightness, c.a);
    }

    function rebuildOccupiedColors() {
        const next = {};
        if (root.occupiedMode === "palette") {
            for (const key in root.customOccupiedMap) {
                if (root.customOccupiedMap.hasOwnProperty(key))
                    next[key] = root.customOccupiedMap[key];
            }
        } else {
            for (let i = 0; i < root.backgroundColorKeys.length; ++i) {
                const key = root.backgroundColorKeys[i];
                if (root.baseThemeMap[key] !== undefined)
                    next[key] = root.neutralizeColor(root.baseThemeMap[key]);
            }
        }
        Appearance.occupiedThemeColors = next;
    }

    function reapplyTheme() {
        themeFileView.reload()
        if (occupiedPaletteLoader.item)
            occupiedPaletteLoader.item.reload()
    }

    function applyColors(fileContent) {
        try {
            const map = root.normalizeThemeJson(fileContent);
            if (!map)
                return;
            root.baseThemeMap = map;
            Appearance.baseThemeColors = map;
            root.rebuildOccupiedColors();
        } catch (e) {
            console.warn("[MaterialThemeLoader] Failed to parse theme colors:", e);
        }
    }

    function applyOccupiedPalette(fileContent) {
        try {
            const map = root.normalizeThemeJson(fileContent);
            if (!map)
                return;
            root.customOccupiedMap = map;
            root.rebuildOccupiedColors();
        } catch (e) {
            console.warn("[MaterialThemeLoader] Failed to parse occupied palette:", e);
        }
    }

    function resetFilePathNextTime() {
        resetFilePathNextWallpaperChange.enabled = true
    }

    Connections {
        id: resetFilePathNextWallpaperChange
        enabled: false
        target: Config.options.background
        function onWallpaperPathChanged() {
            root.filePath = ""
            root.filePath = Directories.generatedMaterialThemePath
            resetFilePathNextWallpaperChange.enabled = false
        }
    }

    Timer {
        id: delayedFileRead
        interval: Config.options?.hacks?.arbitraryRaceConditionDelay ?? 100
        repeat: false
        running: false
        onTriggered: {
            root.applyColors(themeFileView.text())
        }
    }

    FileView {
        id: themeFileView
        path: Qt.resolvedUrl(root.filePath)
        watchChanges: true
        onFileChanged: {
            this.reload()
            delayedFileRead.start()
        }
        onLoadedChanged: {
            const fileContent = themeFileView.text()
            root.applyColors(fileContent)
        }
        onLoadFailed: root.resetFilePathNextTime();
    }

    Timer {
        id: delayedOccupiedRead
        interval: Config.options?.hacks?.arbitraryRaceConditionDelay ?? 100
        repeat: false
        running: false
        onTriggered: {
            if (occupiedPaletteLoader.item)
                root.applyOccupiedPalette(occupiedPaletteLoader.item.text())
        }
    }

    LazyLoader {
        id: occupiedPaletteLoader
        active: root.occupiedPalettePath.length > 0
        component: FileView {
            id: occupiedPaletteFileView
            path: root.occupiedPalettePath
            watchChanges: true
            onFileChanged: {
                this.reload()
                delayedOccupiedRead.start()
            }
            onLoaded: root.applyOccupiedPalette(occupiedPaletteFileView.text())
        }
    }

    function toggleLightDark() {
        const currentlyDark = Appearance.m3colors.darkmode;
        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", currentlyDark ? "light" : "dark", "--noswitch"]);
    }

    GlobalShortcut {
        name: "toggleLightDark"
        description: "Toggles between dark theme and light theme"

        onPressed: {
            root.toggleLightDark();
        }
    }

    IpcHandler {
        target: "theme"

        function toggleLightDark(): void {
            root.toggleLightDark();
        }
    }
}
