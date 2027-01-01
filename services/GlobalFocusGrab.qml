pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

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
    // (MenuFocus.yieldKeyboard) or was clicked (MenuFocus.clickAway), and when the top menu changes (a menu closing hands the keyboard
    // to the one below a frame later; Hyprland gives it to a window in between). Hyprland clears
    // a grab when a window outside it has the focus, which would close every menu. The grab
    // resumes a little after the top menu has the keyboard.
    property bool paused: false
    function pauseForHandover() {
        root.paused = true;
        if (MenuFocus.yielding || MenuFocus.clickedAway)
            resumeTimer.stop();
        else
            resumeTimer.restart();
    }
    Connections {
        target: MenuFocus
        function onYieldingChanged() {
            root.pauseForHandover();
        }
        function onClickedAwayChanged() {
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
    // overview under the mouse took the keyboard from the launcher opened above it. A click on a menu
    // below the top one ends the grab too, and raises that menu. Popups outside the stack stay grabbed.
    readonly property list<var> grabbed: root.dismissable.filter(w => w === MenuFocus.top || !MenuFocus.stack.includes(w))

    // Menus stay open without the keyboard; small popups outside the stack close
    function clickedOutside() {
        // A click on a menu below the top one. The grab usually keeps that click from the menu.
        if (MenuFocus.hovered && MenuFocus.hovered !== MenuFocus.top && MenuFocus.stack.includes(MenuFocus.hovered))
            MenuFocus.raise(MenuFocus.hovered);
        else if (Date.now() - MenuFocus.raisedAt < root.switchWindow)
            root.pauseForHandover();
        else if (root.dismissable.some(w => MenuFocus.stack.includes(w))) {
            MenuFocus.clickAway();
            if (Date.now() - root.lastWindowFocus > root.switchWindow) // Not when a new window took the focus itself
                focusTimer.restart();
        } else
            root.dismiss();
    }

    // The click only ended the grab: Hyprland would give the keyboard to the window that had it before.
    // Focus the clicked window instead, once the menus have dropped the keyboard.
    property real lastWindowFocus: 0
    Timer {
        id: focusTimer
        interval: 32
        onTriggered: if (MenuFocus.clickedAway) focusClicked.running = true
    }
    Process {
        id: focusClicked
        command: ["hyprctl", "repl", `
            local cursor, found, rank = hl.get_cursor_pos(), nil, nil
            local shown = {}
            for _, monitor in ipairs(hl.get_monitors()) do
                if monitor.active_workspace then shown[monitor.active_workspace.id] = true end
                if monitor.active_special_workspace then shown[monitor.active_special_workspace.id] = true end
            end
            for _, window in ipairs(hl.get_windows()) do
                if window.mapped and not window.hidden and window.workspace and shown[window.workspace.id]
                        and cursor.x >= window.at.x and cursor.x < window.at.x + window.size.x
                        and cursor.y >= window.at.y and cursor.y < window.at.y + window.size.y then
                    -- Special workspaces are above, then fullscreen, floating and tiled windows
                    local own = (window.workspace.id < 0 and 0 or 10000) + (window.fullscreen > 0 and 0 or window.floating and 1000 or 2000)
                        + window.focus_history_id
                    if not rank or own < rank then found, rank = window, own end
                end
            end
            if found then hl.dispatch(hl.dsp.focus({ window = "address:" .. found.address })) end
            return found and found.address or "none"
        `]
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) console.warn("[GlobalFocusGrab]", text.trim())
        }
        stdout: StdioCollector {
            onStreamFinished: if (!/^(none|0x[0-9a-f]+)$/.test(text.trim())) console.warn("[GlobalFocusGrab]", text.trim())
        }
    }

    HyprlandFocusGrab {
        id: grab
        windows: root.grabbed.every(w => !w?.focusable) || root.grabbed.some(w => hasActive(w?.contentItem)) ? [...root.grabbed, ...root.persistent] : [...root.grabbed]
        active: root.dismissable.length > 0 && !root.paused && (!MenuFocus.top || root.dismissable.includes(MenuFocus.top))
        onCleared: () => {
            root.afterCleared(() => root.clickedOutside(), () => root.pauseForHandover());
        }
    }

    // A three-finger workspace swipe ends with Hyprland refocusing whatever is under the pointer, and
    // that ends every focus grab when it is a window (the keys that switch workspaces do not). A grab
    // that ends around a workspace change is taken again instead of leaving the menus without keyboard. Hyprland reports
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
            else if (event.name === "activewindowv2")
                root.lastWindowFocus = Date.now();
        }
    }

    Timer {
        id: clearDecision
        interval: 150
        onTriggered: {
            const pending = [...root.pendingClears]; // A copy: the property itself is emptied next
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
