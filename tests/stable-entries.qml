import QtQuick
import Quickshell
import "modules/common/functions/stable_entries.js" as StableEntries // test_stable_entries.py links modules/ beside it

// Driven by test_stable_entries.py. Rows of a ScriptModel with objectProp and a DelegateChooser, as in
// the quick toggles and the VPN list, get fresh entries on each change (like a re-read config or
// connection list). Each row must stay the type it was made for. Without StableEntries, Quickshell
// 0.3.2 rewrites the rows after a changed one in place (the control below shows it when it still does).
ShellRoot {
    id: root
    property var source: root.make(["network", "bluetooth", "mic", "audio"])
    readonly property var cache: ({})
    readonly property var reused: StableEntries.reuse(root.cache, root.source)
    property var failures: []

    function make(types) {
        return types.map(type => ({ type: type, size: type === "mic" ? 2 : 1 }));
    }
    function check(value, message) {
        if (!value)
            root.failures.push(message);
    }
    function rows(repeater) {
        const result = [];
        for (let i = 0; i < repeater.count; i++) {
            const item = repeater.itemAt(i);
            result.push(item.kind === item.modelData.type ? item.kind : `${item.modelData.type} in a ${item.kind} row`);
        }
        return result.join(" ");
    }

    component Toggle: Item {
        required property var modelData
        property string kind
    }
    component Toggles: Repeater {
        delegate: DelegateChooser {
            role: "type"
            DelegateChoice { roleValue: "network"; Toggle { kind: "network" } }
            DelegateChoice { roleValue: "bluetooth"; Toggle { kind: "bluetooth" } }
            DelegateChoice { roleValue: "mic"; Toggle { kind: "mic" } }
            DelegateChoice { roleValue: "audio"; Toggle { kind: "audio" } }
            DelegateChoice { roleValue: "darkMode"; Toggle { kind: "darkMode" } }
        }
    }
    Item {
        Toggles {
            id: fixed
            model: ScriptModel { values: root.reused; objectProp: "type" }
        }
        Toggles {
            id: control
            model: ScriptModel { values: root.source; objectProp: "type" }
        }
    }

    readonly property var steps: [
        { label: "remove the second", types: ["network", "mic", "audio"] },
        { label: "move one to the front", types: ["audio", "network", "mic"] },
        { label: "add one in the middle", types: ["audio", "darkMode", "network", "mic"] },
        { label: "same toggles again", types: ["audio", "darkMode", "network", "mic"] },
    ]
    property int step: 0
    property bool controlMixed: false
    Timer {
        running: true
        interval: 50
        repeat: true
        onTriggered: {
            if (root.step > 0) {
                const expected = root.steps[root.step - 1].types.join(" ");
                root.check(root.rows(fixed) === expected, `${root.steps[root.step - 1].label}: ${root.rows(fixed)}`);
                root.controlMixed = root.controlMixed || root.rows(control) !== expected;
            }
            if (root.step === root.steps.length) {
                const same = root.reused[0] === StableEntries.reuse(root.cache, root.make(["audio"]))[0];
                root.check(same, "an unchanged entry is the same object");
                console.log(root.failures.length ? "FAIL: " + root.failures.join("; ") : "PASS: rows keep their types");
                console.log(root.controlMixed ? "CONTROL: without it, rows were mixed (Quickshell bug still present)"
                    : "CONTROL: without it, rows stayed right (Quickshell fixed; see README.md)");
                Qt.quit();
                return;
            }
            root.source = root.make(root.steps[root.step].types);
            root.step++;
        }
    }
}
