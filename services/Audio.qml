pragma Singleton
pragma ComponentBehavior: Bound
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

/**
 * A nice wrapper for default Pipewire audio sink and source,
 * with a PulseAudio (pactl) fallback when PipeWire has no default sink.
 */
Singleton {
    id: root

    // Misc props
    property bool ready: Pipewire.defaultAudioSink?.ready ?? false
    property PwNode sink: Pipewire.defaultAudioSink
    property PwNode source: Pipewire.defaultAudioSource
    readonly property real hardMaxValue: 2.00 // People keep joking about setting volume to 5172% so...
    property string audioTheme: Config.options.sounds.theme
    readonly property bool usePulseFallback: !(Pipewire.defaultAudioSink?.ready ?? false)
    property real pactlVolume: 0
    property real pactlPendingDelta: 0
    property bool pactlMuted: false
    property real value: !usePulseFallback ? (sink?.audio?.volume ?? 0) : pactlVolume
    property bool muted: !usePulseFallback ? (sink?.audio?.muted ?? false) : pactlMuted
    
    function friendlyDeviceName(node) {
        return (node?.nickname || node?.description || Translation.tr("Unknown"));
    }
    function appNodeDisplayName(node) {
        return (node?.properties?.["application.name"] || node?.description || node?.name || "")
    }

    // Lists
    function correctType(node, isSink) {
        return (node.isSink === isSink) && node.audio
    }
    function appNodes(isSink) {
        return Pipewire.nodes.values.filter((node) => { // Should be list<PwNode> but it breaks ScriptModel
            return root.correctType(node, isSink) && node.isStream
        })
    }
    function devices(isSink) {
        return Pipewire.nodes.values.filter(node => {
            return root.correctType(node, isSink) && !node.isStream
        })
    }
    readonly property list<var> outputAppNodes: root.appNodes(true)
    readonly property list<var> inputAppNodes: root.appNodes(false)
    readonly property list<var> outputDevices: root.devices(true)
    readonly property list<var> inputDevices: root.devices(false)

    // Signals
    signal sinkProtectionTriggered(string reason);

    // Controls
    function toggleMute() {
        if (!usePulseFallback && Audio.sink?.audio) {
            Audio.sink.audio.muted = !Audio.sink.audio.muted
        } else {
            Quickshell.execDetached(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"])
        }
    }

    function toggleMicMute() {
        if (!usePulseFallback && Audio.source?.audio) {
            Audio.source.audio.muted = !Audio.source.audio.muted
        } else {
            Quickshell.execDetached(["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle"])
        }
    }

    function adjustVolume(delta) {
        if (!delta || isNaN(delta))
            return;
        if (!usePulseFallback && Audio.sink?.audio) {
            Audio.sink.audio.volume = Math.max(0, Math.min(1, Audio.sink.audio.volume + delta));
        } else {
            root.pactlPendingDelta += delta;
            const pctStep = Math.trunc(root.pactlPendingDelta * 100);
            if (pctStep === 0)
                return;
            root.pactlPendingDelta -= pctStep / 100.0;
            const nextPct = Math.max(0, Math.min(100, Math.round(Audio.pactlVolume * 100) + pctStep));
            root.pactlVolume = nextPct / 100.0;
            Quickshell.execDetached(["pactl", "set-sink-volume", "@DEFAULT_SINK@", `${nextPct}%`]);
        }
    }

    function adjustVolumeFromWheel(event) {
        if (!event)
            return;
        let delta = 0;
        if (event.pixelDelta && event.pixelDelta.y !== 0) {
            delta = event.pixelDelta.y * 0.0012;
        } else if (event.angleDelta && event.angleDelta.y !== 0) {
            const step = Audio.value < 0.1 ? 0.02 : 0.04;
            delta = (event.angleDelta.y / 120.0) * step;
        }
        if (delta !== 0)
            adjustVolume(delta);
    }

    function incrementVolume() {
        const step = (!usePulseFallback && Audio.sink?.audio) ? (Audio.value < 0.1 ? 0.01 : 0.02) : 0.05;
        adjustVolume(step);
    }

    function decrementVolume() {
        const step = (!usePulseFallback && Audio.sink?.audio) ? (Audio.value < 0.1 ? 0.01 : 0.02) : 0.05;
        adjustVolume(-step);
    }

    // PulseAudio fallback listeners
    Process {
        id: pactlReadProc
        command: ["bash", "-c", "printf '%s;%s\\n' \"$(pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -oE '[0-9]+%' | head -n1 | tr -d '%')\" \"$(pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | awk '{print $2}')\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(";");
                const pct = parseInt(parts[0], 10);
                if (!isNaN(pct)) root.pactlVolume = pct / 100.0;
                if (parts[1]) root.pactlMuted = (parts[1].trim() === "yes");
            }
        }
    }

    Process {
        id: pactlSubProc
        running: root.usePulseFallback
        command: ["pactl", "subscribe"]
        stdout: SplitParser {
            onRead: data => {
                if (data.includes("sink") || data.includes("server")) {
                    pactlReadProc.running = true;
                }
            }
        }
    }

    onUsePulseFallbackChanged: {
        if (usePulseFallback) pactlReadProc.running = true;
    }

    Component.onCompleted: {
        if (usePulseFallback) pactlReadProc.running = true;
    }

    function setDefaultSink(node) {
        Pipewire.preferredDefaultAudioSink = node;
    }

    function setDefaultSource(node) {
        Pipewire.preferredDefaultAudioSource = node;
    }

    // Internals
    PwObjectTracker {
        objects: [sink, source]
    }

    Connections { // Protection against sudden volume changes
        target: sink?.audio ?? null
        property bool lastReady: false
        property real lastVolume: 0
        function onVolumeChanged() {
            if (!Config.options.audio.protection.enable) return;
            const newVolume = sink.audio.volume;
            // when resuming from suspend, we should not write volume to avoid pipewire volume reset issues
            if (isNaN(newVolume) || newVolume === undefined || newVolume === null) {
                lastReady = false;
                lastVolume = 0;
                return;
            }
            if (!lastReady) {
                lastVolume = newVolume;
                lastReady = true;
                return;
            }
            const maxAllowedIncrease = Config.options.audio.protection.maxAllowedIncrease / 100; 
            const maxAllowed = Config.options.audio.protection.maxAllowed / 100;

            if (newVolume - lastVolume > maxAllowedIncrease) {
                sink.audio.volume = lastVolume;
                root.sinkProtectionTriggered(Translation.tr("Illegal increment"));
            } else if (newVolume > maxAllowed || newVolume > root.hardMaxValue) {
                root.sinkProtectionTriggered(Translation.tr("Exceeded max allowed"));
                sink.audio.volume = Math.min(lastVolume, maxAllowed);
            }
            lastVolume = sink.audio.volume;
        }
    }

    function playSystemSound(soundName) {
        const ogaPath = `/usr/share/sounds/${root.audioTheme}/stereo/${soundName}.oga`;
        const oggPath = `/usr/share/sounds/${root.audioTheme}/stereo/${soundName}.ogg`;

        // Try playing .oga first
        let command = [
            "ffplay",
            "-nodisp",
            "-autoexit",
            ogaPath
        ];
        Quickshell.execDetached(command);

        // Also try playing .ogg (ffplay will just fail silently if file doesn't exist)
        command = [
            "ffplay",
            "-nodisp",
            "-autoexit",
            oggPath
        ];
        Quickshell.execDetached(command);
    }
}
