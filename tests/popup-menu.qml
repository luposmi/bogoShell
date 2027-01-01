import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.cheatsheet

// Driven by test_popup_menu_ui.py: the launcher's menu under a resting and a moving pointer
// (events are sent inside the window), and that the cheatsheet shows all columns.
ShellRoot {
    id: root
    property int phase: 0
    property int ticks: 0
    property var list: null
    property var input: null
    readonly property int rowHeight: 38
    readonly property point pointer: Qt.point(200, 4 * root.rowHeight + 10) // The fifth row

    CenteredPopupMenu {
        id: menu
        layerNamespace: "quickshell:popup-test"
        items: Array.from({ length: 30 }, (_, i) => ({ title: `Entry ${i}` })).filter(item => item.title.includes(menu.searchText))
    }

    PanelWindow {
        id: sheetWindow
        visible: root.phase >= 10
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:cheatsheet-test"
        exclusionMode: ExclusionMode.Ignore
        color: Appearance.m3colors.m3surfaceContainerLow
        implicitWidth: sheet.implicitWidth
        implicitHeight: sheet.implicitHeight
        mask: Region {} // Clicks go through
        CheatsheetKeybinds {
            id: sheet
            anchors.fill: parent
        }
    }

    TestCase { id: driver; when: false; name: "PopupMenu" }
    function check(value, message) {
        if (!value) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }
    function move(dx = 0, dy = 0) {
        driver.mouseMove(root.list, root.pointer.x + dx, root.pointer.y + dy);
    }

    Component.onCompleted: {
        Config.blockWrites = true;
        MenuFocus.yieldKeyboard(); // The keyboard stays with the windows
    }

    Timer {
        running: true
        interval: 150
        repeat: true
        onTriggered: {
            root.check(++root.ticks < 100, "timed out in phase " + root.phase);
            if (root.phase === 0) { // Settings have loaded
                menu.open = true;
            } else if (root.phase === 1) { // Right after opening: its animation still moves the menu
                root.list = driver.qtest_results.findChild(menu, "popupResultList");
                root.input = driver.qtest_results.findChild(menu, "popupSearchInput");
                if (!root.list || !root.input || root.list.count !== 30 || root.list.height < 100)
                    return;
                driver.parent = root.list;
                root.move();
                root.move(1, 0);
                root.move();
                root.check(root.list.currentIndex === 0, "opening under the pointer selected " + root.list.currentIndex);
            } else if (root.phase === 4) { // Settled
                root.move();
                root.check(root.list.currentIndex === 0, "a resting pointer selected " + root.list.currentIndex);
                root.input.text = "2";
            } else if (root.phase === 5) {
                root.check(root.list.count === 12, "the search filters: " + root.list.count);
                root.move();
                root.check(root.list.currentIndex === 0, "new results under the pointer selected " + root.list.currentIndex);
                root.input.text = "";
            } else if (root.phase === 6) {
                root.list.contentY = 3 * root.rowHeight;
            } else if (root.phase === 7) {
                root.move();
                root.check(root.list.currentIndex === 0, "scrolling under the pointer selected " + root.list.currentIndex);
                root.list.contentY = 0;
            } else if (root.phase === 8) {
                root.move(1, 0);
                root.check(root.list.currentIndex === 4, "moving the pointer selects its row: " + root.list.currentIndex);
                root.move(1, root.rowHeight);
                root.check(root.list.currentIndex === 5, "moving on selects the next row: " + root.list.currentIndex);
                root.input.forceActiveFocus();
                driver.keyClick(Qt.Key_J, Qt.ShiftModifier);
                root.check(root.list.currentIndex === 6, "Shift+J moves down: " + root.list.currentIndex);
                root.check(root.input.text === "", "Shift+J does not type into search: " + JSON.stringify(root.input.text));
                driver.keyClick(Qt.Key_K, Qt.ShiftModifier);
                root.check(root.list.currentIndex === 5, "Shift+K moves up: " + root.list.currentIndex);
                root.check(root.input.text === "", "Shift+K does not type into search: " + JSON.stringify(root.input.text));
                menu.open = false;
            } else if (root.phase === 9) {
                driver.parent = null;
            } else if (root.phase === 12) {
                const flickable = driver.qtest_results.findChild(sheet, "cheatsheetFlickable");
                root.check(HyprlandKeybinds.keybinds.length > 0 && flickable.contentWidth > 300, "the binds are listed: " + flickable.contentWidth);
                root.check(flickable.contentWidth <= flickable.width + 1, `all columns fit: ${flickable.contentWidth} in ${flickable.width}`);
                root.check(flickable.contentHeight <= flickable.height + 1, `all rows fit: ${flickable.contentHeight} in ${flickable.height}`);
                sheet.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + "/cheatsheet.png"));
            } else if (root.phase === 14) {
                console.log("PASS: popup menu under the pointer and cheatsheet size");
                Qt.quit();
            }
            root.phase++;
        }
    }
}
