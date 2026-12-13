pragma Singleton

import QtQuick
import qs.modules.common
import Quickshell
import Quickshell.Io

/**
 * Selection-free screenshots of the focused window, the focused screen or all screens.
 * Each one is saved to ~/Pictures/Screenshots, copied to the clipboard, and announced with
 * `taken` so the on-screen display can show what was captured.
 */
Singleton {
    id: root

    property string lastKind: ""
    property string lastPath: ""
    property string lastLabel: ""
    property string lastError: ""
    signal taken()

    function capture(kind) {
        if (captureProc.running)
            return;
        captureProc.kind = kind;
        captureProc.command = [`${Directories.scriptPath}/images/capture-screenshot.sh`, kind];
        captureProc.running = true;
    }

    Process {
        id: captureProc
        property string kind: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let result;
                try {
                    result = JSON.parse(text.trim());
                } catch (e) {
                    result = { kind: captureProc.kind, error: Translation.tr("Screenshot failed") };
                }
                root.lastKind = result.kind ?? captureProc.kind;
                root.lastPath = result.path ?? "";
                root.lastLabel = result.label ?? "";
                root.lastError = result.error ?? "";
                root.taken();
            }
        }
    }

    IpcHandler {
        target: "screenshot"

        function window(): void {
            root.capture("window");
        }
        function screen(): void {
            root.capture("screen");
        }
        function all(): void {
            root.capture("all");
        }
    }
}
