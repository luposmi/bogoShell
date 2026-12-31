pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.modules.common.functions

/**
 * Shows failed task and network actions as notifications. A failure that is already
 * readable in its open menu is left to that menu.
 */
Singleton {
    id: root

    // Makes sure the singleton exists
    function load() {}

    function show(app: string, title: string, message: string): void {
        // The reason is on the last line; notifications read their text as markup
        const lines = message.split("\n").map(line => line.trim()).filter(line => line);
        const reason = (lines[lines.length - 1] ?? "").slice(0, 200);
        Quickshell.execDetached(["notify-send", "-a", app, "--", title, StringUtils.escapeHtml(reason)]);
    }

    Connections {
        target: Taskwarrior
        function onActionFailed(title, message) {
            if (!GlobalStates.clockPopupOpen)
                root.show(Translation.tr("Tasks"), title, message);
        }
    }

    Connections {
        target: Network
        function onActionFailed(title, message, shownInPanel) {
            if (!shownInPanel || !Network.detailsWanted)
                root.show(Translation.tr("Network"), title, message);
        }
    }
}
