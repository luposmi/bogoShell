import QtQuick
import Quickshell
import qs.modules.common
import qs.services

ShellRoot {
    id: root
    property int phase: 0
    property int ticks: 0
    property bool sawMidBlend: false

    function check(condition, message) {
        if (!condition) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }

    function approx(a, b, eps) {
        return Math.abs(a - b) <= (eps || 0.02);
    }

    Component.onCompleted: {
        Config.blockWrites = true;
        Config.options.appearance.occupiedTheme.transitionMs = 200;
        MaterialThemeLoader.applyColors(JSON.stringify({
            background: "#12140f",
            surface: "#12140f",
            surface_container_lowest: "#0d0f0a",
            surface_container_low: "#1a1c17",
            surface_container: "#1e201b",
            surface_container_high: "#292b25",
            surface_container_highest: "#343530",
            outline: "#8e9285",
            outline_variant: "#44483d",
            on_background: "#e3e3db",
            on_surface: "#e3e3db",
            on_surface_variant: "#c4c8b9",
            primary: "#afd18a",
            primary_container: "#4d6b2f",
            secondary: "#bdcca9",
            tertiary: "#f8b1e1"
        }));
    }

    Timer {
        interval: 25
        running: true
        repeat: true
        onTriggered: {
            root.ticks++;
            root.check(root.ticks < 240, "timeout in phase " + root.phase + " blend=" + Appearance.occupiedThemeBlend);
            if (root.phase === 0) {
                // Base wallpaper theme (empty workspace 1)
                root.check(!MaterialThemeLoader.activeWorkspaceOccupied, "empty workspace is not occupied");
                root.check(Appearance.m3colors.m3background === Qt.color("#12140f"), "base m3background loaded: " + Appearance.m3colors.m3background);
                root.check(Appearance.m3colors.m3surfaceContainerLow === Qt.color("#1a1c17"), "base m3surfaceContainerLow loaded");
                root.check(Appearance.m3colors.m3primary === Qt.color("#afd18a"), "base m3primary loaded");
                root.check(Appearance.m3colors.darkmode === true, "darkmode detected");
                root.check(Appearance.m3colors.m3background.hslSaturation > 0.08, "base background has green tint");

                // Open a terminal window on active workspace 1
                HyprlandData.windowList = [{ address: "0x1", workspace: { id: 1 }, mapped: true, hidden: false }];
                root.check(MaterialThemeLoader.activeWorkspaceOccupied, "workspace with mapped window is occupied");
                root.phase = 1;
            } else if (root.phase === 1) {
                if (Appearance.occupiedThemeBlend > 0.05 && Appearance.occupiedThemeBlend < 0.95)
                    root.sawMidBlend = true;
                if (Appearance.occupiedThemeBlend < 0.999)
                    return;
                root.check(root.sawMidBlend, "occupiedThemeBlend animated smoothly through intermediate values");
                root.check(Appearance.m3colors.m3background.hslSaturation < 0.005, "occupied m3background is neutral gray: " + Appearance.m3colors.m3background);
                root.check(root.approx(Appearance.m3colors.m3background.hslLightness, Qt.color("#12140f").hslLightness, 0.01), "occupied m3background keeps lightness");
                root.check(Appearance.m3colors.m3surfaceContainerLow.hslSaturation < 0.005, "occupied m3surfaceContainerLow (bar/menu bg) is neutral: " + Appearance.m3colors.m3surfaceContainerLow);
                root.check(Appearance.colors.colBarCovered.hslSaturation < 0.005, "colBarCovered is neutral: " + Appearance.colors.colBarCovered);
                root.check(Appearance.colors.colBarGlass.hslSaturation > 0.05, "colBarGlass keeps the wallpaper's hue: " + Appearance.colors.colBarGlass);
                root.check(Appearance.colors.colLayer0Base.hslSaturation < 0.005, "occupied colLayer0Base suppresses extraBackgroundTint: " + Appearance.colors.colLayer0Base);
                root.check(Appearance.m3colors.m3outlineVariant.hslSaturation < 0.005, "occupied m3outlineVariant is neutral");
                // General accent theme must remain untouched
                root.check(Appearance.m3colors.m3primary === Qt.color("#afd18a"), "occupied m3primary stays green: " + Appearance.m3colors.m3primary);
                root.check(Appearance.m3colors.m3primaryContainer === Qt.color("#4d6b2f"), "occupied m3primaryContainer stays green");
                root.check(Appearance.m3colors.m3secondary === Qt.color("#bdcca9"), "occupied m3secondary stays intact");
                root.check(Appearance.m3colors.m3tertiary === Qt.color("#f8b1e1"), "occupied m3tertiary stays intact");

                // Switch to custom terminal palette loaded from palettePath on disk
                Config.options.appearance.occupiedTheme.palettePath = Quickshell.env("TEST_PALETTE_PATH");
                Config.options.appearance.occupiedTheme.mode = "palette";
                root.phase = 2;
            } else if (root.phase === 2) {
                if (Appearance.m3colors.m3primary !== Qt.color("#b7bdf8"))
                    return;
                root.check(Appearance.m3colors.m3background === Qt.color("#040407"), "palette file overrides m3background: " + Appearance.m3colors.m3background);
                root.check(Appearance.m3colors.m3surfaceContainerLow === Qt.color("#0b0b12"), "palette file overrides m3surfaceContainerLow");
                root.check(Appearance.m3colors.m3primary === Qt.color("#b7bdf8"), "palette file overrides accent m3primary: " + Appearance.m3colors.m3primary);
                root.check(Appearance.m3colors.m3secondary === Qt.color("#f5a97f"), "palette file overrides secondary peach: " + Appearance.m3colors.m3secondary);
                root.check(Appearance.m3colors.m3tertiary === Qt.color("#f8b1e1"), "palette mode leaves unspecified keys at base");

                // Switch to empty workspace 2 -> reverts to base green theme
                HyprlandData.activeWorkspace = { id: 2 };
                root.check(!MaterialThemeLoader.activeWorkspaceOccupied, "switching to empty workspace clears occupied state");
                root.phase = 3;
            } else if (root.phase === 3 && Appearance.occupiedThemeBlend <= 0.001) {
                root.check(Appearance.m3colors.m3background === Qt.color("#12140f"), "unoccupied restores base m3background: " + Appearance.m3colors.m3background);
                root.check(Appearance.m3colors.m3primary === Qt.color("#afd18a"), "unoccupied restores base m3primary");

                // Toggle occupiedTheme.enable = false keeps base even on occupied workspace 1
                Config.options.appearance.occupiedTheme.enable = false;
                HyprlandData.activeWorkspace = { id: 1 };
                root.check(MaterialThemeLoader.desiredOccupiedBlend === 0, "disabled occupiedTheme keeps blend at 0");
                console.log("PASS: occupied theme background neutralization, workspace tracking, and custom palette override");
                Qt.quit();
            }
        }
    }
}
