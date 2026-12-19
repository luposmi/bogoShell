pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland

/**
 * Manages a HyprlandFocusGrab that's to be shared by all windows.
 * "Persistent" is for windows that should always be included but not closed on dismiss, like bar and onscreen keyboard.
 * "Dismissable" is for stuff like sidebars
 */ 
Singleton {
    id: root

    signal dismissed()

    property list<var> persistent: []
    property list<var> dismissable: []

    function dismiss() {
        root.dismissable = [];
        root.dismissed();
    }

    Component.onCompleted: {
        console.log("[GlobalFocusGrab] Initialized");
    }

    function addPersistent(window) {
        if (root.persistent.indexOf(window) === -1) {
            root.persistent.push(window);
        }
    }

    function removePersistent(window) {
        var index = root.persistent.indexOf(window);
        if (index !== -1) {
            root.persistent.splice(index, 1);
        }
    }

    function addDismissable(window) {
        if (root.dismissable.indexOf(window) === -1) {
            root.dismissable.push(window);
        }
    }

    function removeDismissable(window) {
        var index = root.dismissable.indexOf(window);
        if (index !== -1) {
            root.dismissable.splice(index, 1);
        }
    }

    function hasActive(element) {
        return element?.activeFocus || Array.from(
            element?.children
        ).some(
            (child) => hasActive(child)
        );
    }

    // Paused while the keyboard changes hands: while a window is focused with the menus open
    // (MenuFocus.yieldKeyboard), and when the top menu changes (a menu closing hands the keyboard
    // to the one below a frame later; Hyprland gives it to a window in between). Hyprland clears
    // a grab when a window outside it has the focus, which would close every menu. The grab
    // resumes a little after the top menu has the keyboard.
    property bool paused: false
    function pauseForHandover() {
        root.paused = true;
        if (MenuFocus.yielding)
            resumeTimer.stop();
        else
            resumeTimer.restart();
    }
    Connections {
        target: MenuFocus
        function onYieldingChanged() {
            root.pauseForHandover();
        }
        function onTopChanged() {
            root.pauseForHandover();
        }
    }
    Timer {
        id: resumeTimer
        interval: 150
        onTriggered: root.paused = false
    }

    // Of the menus on the MenuFocus stack only the top one is in the grab. When the keyboard is not
    // on a grabbed surface (the grab starting, the mouse moving), Hyprland gives it to the grabbed
    // surface under the mouse, whatever its keyboard focus setting: with all menus grabbed, an
    // overview under the mouse took the keyboard from the launcher opened above it. Clicking a menu
    // below the top one now counts as clicking outside. Popups outside the stack stay grabbed.
    readonly property list<var> grabbed: root.dismissable.filter(w => w === MenuFocus.top || !MenuFocus.stack.includes(w))

    HyprlandFocusGrab {
        id: grab
        windows: root.grabbed.every(w => !w?.focusable) || root.grabbed.some(w => hasActive(w?.contentItem)) ? [...root.grabbed, ...root.persistent] : [...root.grabbed]
        active: root.dismissable.length > 0 && !root.paused
        onCleared: () => {
            root.afterCleared(() => root.dismiss(), () => root.pauseForHandover());
        }
    }

    // A three-finger workspace swipe ends with Hyprland refocusing whatever is under the pointer, and
    // that ends every focus grab when it is a window (the keys that switch workspaces do not). A grab
    // that ends around a workspace change is taken again instead of closing the menus. Hyprland reports
    // the workspace change on its event socket, which can arrive after the grab ended on Wayland, so
    // the decision waits a moment. For every grab in the shell (also the Super+G overlay's own grab).
    property real lastWorkspaceChange: 0
    readonly property int switchWindow: 400 // ms on either side of the change
    property list<var> pendingClears: []

    function afterCleared(onDismiss, onRegrab) {
        root.pendingClears = [...root.pendingClears, { at: Date.now(), dismiss: onDismiss, regrab: onRegrab }];
        clearDecision.restart();
    }

    function causedBySwitch(at) {
        return Math.abs(at - root.lastWorkspaceChange) < root.switchWindow;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "workspacev2" || event.name === "workspace")
                root.lastWorkspaceChange = Date.now();
        }
    }

    Timer {
        id: clearDecision
        interval: 150
        onTriggered: {
            const pending = root.pendingClears;
            root.pendingClears = [];
            for (const clear of pending) {
                if (root.causedBySwitch(clear.at))
                    clear.regrab();
                else
                    clear.dismiss();
            }
        }
    }

}
