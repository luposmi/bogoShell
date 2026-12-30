pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

/**
 * One keyboard for all menus. Open menus form a stack: the menu opened last gets the keyboard,
 * the others get none, so hovering an older menu cannot take it, and Esc closes the menus in
 * the reverse order they were opened. When the top menu closes, the one below gets it back.
 *
 * Each menu window registers itself while it is open and binds its keyboard focus to keyboardFocus(window):
 *     Component.onCompleted: MenuFocus.push(panelWindow)
 *     Component.onDestruction: MenuFocus.remove(panelWindow)
 *     WlrLayershell.keyboardFocus: MenuFocus.keyboardFocus(panelWindow)
 *
 * Hyprland does not focus windows while a layer holds exclusive keyboard focus. yieldKeyboard()
 * lets every menu drop it (and pauses the shared focus grab) so a window can be focused while the
 * menus stay open; restoreKeyboard() gives it back to the top menu.
 *
 * A click on a window gives that window the keyboard (GlobalFocusGrab calls clickAway()). The menus stay
 * open and are greyed out (MenuShade); a click on one of them raises it and gives it the keyboard.
 */
Singleton {
    id: root

    // Open menu windows, oldest first
    property list<var> stack: []
    readonly property var top: root.stack.length > 0 ? root.stack[root.stack.length - 1] : null
    property bool yielding: false
    property bool clickedAway: false // Until a menu is clicked or opened
    property real raisedAt: 0
    property var hovered: null // The greyed out menu under the pointer

    function push(window) {
        if (!window)
            return;
        root.clickedAway = false;
        root.stack = [...root.stack.filter(w => w !== window), window];
    }

    // A click on an open menu
    function raise(window) {
        root.raisedAt = Date.now();
        if (root.stack.includes(window))
            root.push(window);
    }

    function clickAway() {
        root.clickedAway = root.stack.length > 0;
    }

    // Also when the window is hidden but kept (such as a sidebar that stays loaded)
    function remove(window) {
        if (!root.stack.includes(window))
            return;
        root.stack = root.stack.filter(w => w !== window);
        if (root.clickedAway) { // It has no keyboard to hand over
            root.clickedAway = root.stack.length > 0;
            return;
        }
        root.closing = [...root.closing.filter(w => w !== window), window];
        closingTimer.restart();
    }

    // Menus just closed, for keyboardFocus(): longer than any menu takes to slide out
    property list<var> closing: []
    Timer {
        id: closingTimer
        interval: 500
        onTriggered: root.closing = []
    }

    function track(window, open) {
        if (open)
            root.push(window);
        else
            root.remove(window);
    }

    function isTop(window) {
        return !root.yielding && !root.clickedAway && root.top === window;
    }

    // The top menu can also lose the keyboard in other ways, such as to a password prompt. Shown only
    // after a moment: a menu that just opened gets the keyboard a little later.
    readonly property bool topActive: root.top?.contentItem?.Window.active ?? false
    property bool topLost: false
    onTopActiveChanged: root.checkTop()
    onTopChanged: root.checkTop()
    function checkTop() {
        root.topLost = false;
        lostTimer.stop();
        if (root.top && !root.topActive)
            lostTimer.start();
    }
    Timer {
        id: lostTimer
        interval: 120
        onTriggered: root.topLost = true
    }

    // An open menu that does not have the keyboard: a window or another menu has it
    function withoutKeyboard(window) {
        return root.stack.includes(window) && (window !== root.top || root.topLost || root.clickedAway);
    }

    // A menu that just closed and is still on screen (sliding out) has on-demand focus until it is gone.
    // When a focused layer goes to none, Hyprland refocuses the last focused window if the mouse is over
    // the layer, which switches back to that window's workspace (menu opened on 2, closed on 5).
    function keyboardFocus(window) {
        if (root.isTop(window))
            return WlrKeyboardFocus.Exclusive;
        if (!root.yielding && !root.clickedAway && root.closing.includes(window) && !root.stack.includes(window))
            return WlrKeyboardFocus.OnDemand;
        return WlrKeyboardFocus.None;
    }

    function yieldKeyboard() {
        root.yielding = true;
    }

    function restoreKeyboard() {
        root.yielding = false;
    }

    // An item only has active focus while its window has the keyboard
    function hasActiveFocus(item) {
        return !!item && (item.activeFocus || Array.from(item.children ?? []).some(child => root.hasActiveFocus(child)));
    }

    // For tests that send keys: which open menu really has the keyboard right now
    // (qs -c ii ipc call menuFocus state). keyboard is the stack index of that menu, -1 for none.
    IpcHandler {
        target: "menuFocus"
        function state(): string {
            return JSON.stringify({
                stack: root.stack.length,
                keyboard: root.stack.findIndex(w => root.hasActiveFocus(w?.contentItem)),
                yielding: root.yielding,
                lost: root.topLost || root.clickedAway
            });
        }
    }
}
