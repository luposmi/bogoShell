pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../modules/ii/overlay/displays/display_layout.js" as DisplayLayout

/**
 * Monitor layouts: the current one (hyprctl monitors all), applying a new one (hl.monitor rules
 * over hyprctl repl) with a confirmation that reverts after 15 s, and one saved profile per set of
 * connected monitors. A profile is applied again when the shell starts, when monitors are plugged
 * in or out and after a config reload; without one, the Hyprland config's rules apply.
 */
Singleton {
    id: root

    property list<var> entries: [] // Layout entries of the connected monitors (display_layout.js)
    readonly property string key: DisplayLayout.profileKey(root.entries)
    property var profiles: ({}) // key -> profile
    property bool profilesLoaded: false
    readonly property bool hasProfile: root.profiles[root.key] !== undefined

    property bool applying: false
    property bool confirming: false // Applied, waiting for keep() or revert()
    property int secondsLeft: 0
    property var previous: null // The layout before the one being confirmed
    property string error: ""

    readonly property string profilesPath: `${Directories.state}/monitor-profiles.json`

    // Applies a layout and asks for confirmation (keep() or revert(), or reverted after 15 s)
    function applyWithConfirmation(layout) {
        if (DisplayLayout.same(layout, root.entries))
            return;
        if (!root.confirming)
            root.previous = DisplayLayout.clone(root.entries);
        root.confirming = true;
        root.secondsLeft = 15;
        countdown.restart();
        root.apply(layout);
    }
    function keep() {
        if (!root.confirming)
            return;
        root.confirming = false;
        countdown.stop();
        root.saveWhenRead = true;
        root.refresh(); // Save what Hyprland made of it (it can adjust a scale)
    }
    function revert() {
        if (!root.confirming)
            return;
        root.confirming = false;
        countdown.stop();
        if (root.previous)
            root.apply(root.previous);
    }
    // Back to the Hyprland config's rules for these monitors
    function forgetProfile() {
        const profiles = Object.assign({}, root.profiles);
        delete profiles[root.key];
        root.profiles = profiles;
        root.writeProfiles();
        Quickshell.execDetached(["hyprctl", "reload"]);
    }

    function apply(layout) {
        if (DisplayLayout.shownCount(layout) === 0)
            return; // Never without a picture
        root.error = "";
        root.applying = true;
        applyProcess.command = ["hyprctl", "repl", DisplayLayout.toLua(layout, root.entries)];
        applyProcess.running = true;
    }

    property bool saveWhenRead: false
    property bool applyProfileWhenRead: true // At the start
    function refresh() {
        readProcess.running = true;
    }

    function applyProfile() {
        if (root.confirming || root.applying || !root.profilesLoaded)
            return;
        const layout = DisplayLayout.fromProfile(root.entries, root.profiles[root.key]);
        if (layout && !DisplayLayout.same(layout, root.entries))
            root.apply(layout);
    }

    function writeProfiles() {
        profileFile.setText(JSON.stringify(root.profiles, null, 2));
    }

    Process {
        id: readProcess
        command: ["hyprctl", "-j", "monitors", "all"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.entries = DisplayLayout.fromHyprland(JSON.parse(text));
                } catch (e) {
                    console.warn("[DisplayConfig] Cannot read the monitors:", e);
                    return;
                }
                if (root.saveWhenRead) {
                    root.saveWhenRead = false;
                    const profiles = Object.assign({}, root.profiles);
                    profiles[root.key] = DisplayLayout.toProfile(root.entries);
                    root.profiles = profiles;
                    root.writeProfiles();
                }
                if (root.applyProfileWhenRead) {
                    root.applyProfileWhenRead = false;
                    root.applyProfile();
                }
            }
        }
    }

    Process {
        id: applyProcess
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "ok") {
                    root.error = text.trim() || Translation.tr("Hyprland did not accept the layout");
                    console.warn("[DisplayConfig] Applying failed:", text);
                }
            }
        }
        onExited: {
            root.applying = false;
            settle.restart(); // The new modes take a moment
        }
    }
    Timer {
        id: settle
        interval: 700
        onTriggered: root.refresh()
    }

    Timer {
        id: countdown
        interval: 1000
        repeat: true
        onTriggered: {
            root.secondsLeft--;
            if (root.secondsLeft <= 0)
                root.revert();
        }
    }

    // Plugged in or out, or the config (and so its monitor rules) reloaded: read, then apply the profile
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (["monitoradded", "monitoraddedv2", "monitorremoved", "monitorremovedv2", "configreloaded"].includes(event.name))
                changed.restart();
        }
    }
    Timer {
        id: changed
        interval: 400
        onTriggered: {
            root.applyProfileWhenRead = true;
            root.refresh();
        }
    }

    FileView {
        id: profileFile
        path: root.profilesPath
        printErrors: false // Missing until something is saved
        onLoaded: {
            try {
                const parsed = JSON.parse(profileFile.text() || "{}");
                root.profiles = parsed && typeof parsed === "object" ? parsed : {};
            } catch (e) {
                root.profiles = {};
            }
            root.profilesLoaded = true;
            root.applyProfile();
        }
        onLoadFailed: root.profilesLoaded = true // No profiles yet
    }

    Component.onCompleted: root.refresh()
}
