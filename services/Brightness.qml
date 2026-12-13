pragma Singleton
pragma ComponentBehavior: Bound

// From https://github.com/caelestia-dots/shell with modifications.
// License: GPLv3

import qs.modules.common
import qs.modules.common.functions
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick

/**
 * For managing brightness of monitors. Supports both brightnessctl and ddcutil.
 */
Singleton {
    id: root
    signal brightnessChanged()

    property var ddcMonitors: []
    readonly property list<BrightnessMonitor> monitors: Quickshell.screens.map(screen => monitorComp.createObject(root, {
        screen
    }))

    function getMonitorForScreen(screen: ShellScreen): var {
        return monitors.find(m => m.screen === screen);
    }

    property real gammaPendingDelta: 0

    function resolveTargetMonitor(targetScreen): var {
        if (targetScreen) {
            const byScreen = getMonitorForScreen(targetScreen);
            if (byScreen)
                return byScreen;
        }
        const focusedName = Hyprland.focusedMonitor?.name;
        return monitors.find(m => focusedName === m.screen.name) ?? monitors[0] ?? null;
    }

    function applyGammaDelta(gammaDelta: real): void {
        root.gammaPendingDelta += gammaDelta;
        const intStep = Math.trunc(root.gammaPendingDelta);
        if (intStep === 0)
            return;
        root.gammaPendingDelta -= intStep;
        Hyprsunset.setGamma(Hyprsunset.gamma + intStep);
    }

    function adjustBrightness(delta: real, targetScreen): void {
        if (!delta || isNaN(delta))
            return;
        const monitor = resolveTargetMonitor(targetScreen);
        if (delta > 0) {
            if (Hyprsunset.gamma < 100) {
                const gammaDelta = delta * 100;
                const remainingGamma = 100 - Hyprsunset.gamma;
                if (gammaDelta < remainingGamma) {
                    applyGammaDelta(gammaDelta);
                    return;
                }
                root.gammaPendingDelta = 0;
                Hyprsunset.setGamma(100);
                delta -= remainingGamma / 100.0;
            }
            if (monitor && delta > 0)
                monitor.setBrightness(monitor.brightness + delta);
        } else {
            if (monitor && monitor.brightness > 0) {
                const nextBrightness = monitor.brightness + delta;
                if (nextBrightness >= 0) {
                    monitor.setBrightness(nextBrightness);
                } else {
                    monitor.setBrightness(0);
                    applyGammaDelta(nextBrightness * 100);
                }
            } else {
                applyGammaDelta(delta * 100);
            }
        }
    }

    function adjustBrightnessFromWheel(event, targetScreen): void {
        if (!event)
            return;
        let delta = 0;
        if (event.pixelDelta && event.pixelDelta.y !== 0) {
            delta = event.pixelDelta.y * 0.0012;
        } else if (event.angleDelta && event.angleDelta.y !== 0) {
            delta = (event.angleDelta.y / 120.0) * 0.05;
        }
        if (delta !== 0)
            adjustBrightness(delta, targetScreen);
    }

    function increaseBrightness(): void {
        adjustBrightness(0.05, null);
    }

    function decreaseBrightness(): void {
        adjustBrightness(-0.05, null);
    }

    reloadableId: "brightness"

    onMonitorsChanged: {
        ddcMonitors = [];
        ddcProc.running = true;
    }

    function initializeMonitor(i: int): void {
        if (i >= monitors.length)
            return;
        monitors[i].initialize();
    }

    function ddcDetectFinished(): void {
        initializeMonitor(0);
    }

    Process {
        id: ddcProc

        command: ["sh", "-c", "command -v ddcutil >/dev/null 2>&1 && ddcutil detect --brief || true"]
        stdout: SplitParser {
            splitMarker: "\n\n"
            onRead: data => {
                if (data.startsWith("Display ")) {
                    const lines = data.split("\n").map(l => l.trim());
                    root.ddcMonitors.push({
                        name: lines.find(l => l.startsWith("DRM connector:")).split("-").slice(1).join('-'),
                        busNum: lines.find(l => l.startsWith("I2C bus:")).split("/dev/i2c-")[1]
                    });
                }
            }
        }
        onExited: root.ddcDetectFinished()
    }

    Process {
        id: setProc
    }

    component BrightnessMonitor: QtObject {
        id: monitor

        required property ShellScreen screen
        property bool isDdc
        property string busNum
        property int rawMaxBrightness: 100
        property int lastSyncedRaw: -1
        property real brightness
        property real brightnessMultiplier: 1.0
        property real multipliedBrightness: Math.max(0, Math.min(1, brightness * (Config.options.light.antiFlashbang.enable ? brightnessMultiplier : 1)))
        property bool ready: false
        property bool syncingFromHardware: false
        property bool animateChanges: !monitor.isDdc && !monitor.syncingFromHardware

        onBrightnessChanged: {
            if (!monitor.ready || monitor.syncingFromHardware) return;
            root.brightnessChanged();
        }

        Behavior on multipliedBrightness {
            enabled: monitor.animateChanges
            NumberAnimation {
                duration: 200
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveEffects
            }
        }
        onMultipliedBrightnessChanged: {
            if (!monitor.ready || monitor.syncingFromHardware) return;
            if (monitor.isDdc) {
                setTimer.restart();
            } else if (!setTimer.running) {
                setTimer.start();
            }
        }

        function initialize() {
            const match = root.ddcMonitors.find(m => m.name === screen.name && !root.monitors.slice(0, root.monitors.indexOf(this)).some(mon => mon.busNum === m.busNum));
            isDdc = !!match;
            busNum = match?.busNum ?? "";
            initProc.command = isDdc ? ["ddcutil", "-b", busNum, "getvcp", "10", "--brief"] : ["sh", "-c", `echo "a b c $(brightnessctl --class backlight g) $(brightnessctl --class backlight m)"`];
            initProc.running = true;
        }

        readonly property Process initProc: Process {
            stdout: SplitParser {
                onRead: data => {
                    const [, , , current, max] = data.split(" ");
                    const maxVal = parseInt(max);
                    const curVal = parseInt(current);
                    if (!isNaN(maxVal) && maxVal > 0 && !isNaN(curVal)) {
                        const wasReady = monitor.ready;
                        monitor.syncingFromHardware = true;
                        monitor.rawMaxBrightness = maxVal;
                        monitor.lastSyncedRaw = curVal;
                        monitor.brightness = curVal / maxVal;
                        monitor.ready = true;
                        monitor.syncingFromHardware = false;
                        if (wasReady) {
                            root.brightnessChanged();
                        }
                    }
                }
            }
            onExited: (exitCode, exitStatus) => {
                initializeMonitor(root.monitors.indexOf(monitor) + 1);
            }
        }

        // Coalesce rapid updates: 300ms debounce for slow DDC monitors, 16ms (~60Hz) throttle for backlight
        property var setTimer: Timer {
            id: setTimer
            interval: monitor.isDdc ? 300 : 16
            repeat: false
            onTriggered: {
                syncBrightness();
            }
        }

        function syncBrightness() {
            const brightnessValue = Math.max(0, Math.min(1, monitor.multipliedBrightness));
            const rawMax = Math.max(1, monitor.rawMaxBrightness);
            const rawValue = Math.max(1, Math.min(rawMax, Math.round(brightnessValue * rawMax)));
            if (rawValue === monitor.lastSyncedRaw)
                return;
            monitor.lastSyncedRaw = rawValue;
            if (isDdc) {
                setProc.exec(["ddcutil", "-b", busNum, "setvcp", "10", rawValue]);
            } else {
                setProc.exec(["brightnessctl", "--class", "backlight", "s", String(rawValue), "--quiet"]);
            }
        }

        function setBrightness(value: real): void {
            value = Math.max(0, Math.min(1, value));
            monitor.brightness = value;
        }

        function setBrightnessMultiplier(value: real): void {
            monitor.brightnessMultiplier = value;
        }
    }

    Component {
        id: monitorComp

        BrightnessMonitor {}
    }

    // Anti-flashbang
    property int workspaceAnimationDelay: 500
    property int contentSwitchDelay: 30
    property string screenshotDir: "/tmp/quickshell/brightness/antiflashbang"
    function brightnessMultiplierForLightness(x: real): real {
        // I hand picked some values and fitted an exponential curve for this
        // 6.600135 + 216.360356 * e^(-0.0811129189x)
        // Division by 100 is to normalize to [0, 1]
        return (6.600135 + 216.360356 * Math.pow(Math.E, -0.0811129189 * x)) / 100.0;
    }
    Variants {
        model: Quickshell.screens
        Scope {
            id: screenScope
            required property var modelData
            property string screenName: modelData.name
            property string screenshotPath: `${root.screenshotDir}/screenshot-${screenName}.png`
            Connections {
                enabled: Config.options.light.antiFlashbang.enable && Appearance.m3colors.darkmode
                target: Hyprland
                function onRawEvent(event) {
                    if (["activewindowv2", "windowtitlev2"].includes(event.name)) {
                        screenshotTimer.interval = root.contentSwitchDelay;
                        screenshotTimer.restart();
                    } else if (["workspacev2"].includes(event.name)) {
                        screenshotTimer.interval = root.workspaceAnimationDelay;
                        screenshotTimer.restart();
                    }
                }
            }

            Timer {
                id: screenshotTimer
                interval: 700 // This is what I have for a Hyprland ws anim
                onTriggered: {
                    screenshotProc.running = false;
                    screenshotProc.running = true;
                }
            }

            Process {
                id: screenshotProc
                command: ["bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(root.screenshotDir)}'`
                    + ` && grim -o '${StringUtils.shellSingleQuoteEscape(screenScope.screenName)}' -`
                    + ` | magick png:- -colorspace Gray -format "%[fx:mean*100]" info:`
                ]
                stdout: StdioCollector {
                    id: lightnessCollector
                    onStreamFinished: {
                        Quickshell.execDetached(["rm", screenScope.screenshotPath]); // Cleanup
                        const lightness = lightnessCollector.text
                        const newMultiplier = root.brightnessMultiplierForLightness(parseFloat(lightness))
                        Brightness.getMonitorForScreen(screenScope.modelData).setBrightnessMultiplier(newMultiplier)
                    }
                }
            }
        }
    }

    // External trigger points

    IpcHandler {
        target: "brightness"

        function increment(): void {
            root.increaseBrightness();
        }

        function decrement(): void {
            root.decreaseBrightness();
        }

        // Signed step in percent, continuing into gamma below zero like wheel scrolling
        function adjust(percent: string): void {
            root.adjustBrightness(parseFloat(percent) / 100, null);
        }

        function refresh(): void {
            root.initializeMonitor(0);
        }
    }

    GlobalShortcut {
        name: "brightnessIncrease"
        description: "Increase brightness"
        onPressed: root.increaseBrightness()
    }

    GlobalShortcut {
        name: "brightnessDecrease"
        description: "Decrease brightness"
        onPressed: root.decreaseBrightness()
    }
}
