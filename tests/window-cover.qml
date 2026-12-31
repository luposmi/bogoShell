import QtQuick
import Quickshell
import "modules/common/functions/window_cover.js" as WindowCover // test_window_cover.py links modules/ beside it

// Driven by test_window_cover.py. Boxes as hyprctl clients gives them, on a 1920x1200 screen with the bar at
// the left: borders of 2 px are not part of a window's size.
ShellRoot {
    readonly property var area: ({ x: 40, y: 0, width: 1880, height: 1200 })
    function box(x, y, width, height) { return { at: [x, y], size: [width, height] }; }

    Component.onCompleted: {
        const cases = [
            ["no window", [], false],
            ["one window", [box(42, 2, 1876, 1196)], true],
            ["fullscreen, over the bar", [box(0, 0, 1920, 1200)], true],
            ["side by side without gaps", [box(41, 1, 938, 1198), box(981, 1, 938, 1198)], true],
            ["four without gaps", [box(41, 1, 938, 598), box(981, 1, 938, 598), box(41, 601, 938, 598), box(981, 601, 938, 598)], true],
            ["one of the four missing", [box(41, 1, 938, 598), box(981, 1, 938, 598), box(41, 601, 938, 598)], false],
            ["two columns with gaps", [box(44, 8, 930, 1184), box(986, 8, 930, 1184)], false],
            ["one narrow column", [box(42, 2, 926, 1196)], false],
            ["a column scrolled out", [box(42, 2, 926, 1196), box(1920, 2, 926, 1196)], false],
            ["one window behind another", [box(42, 2, 1876, 1196), box(300, 300, 400, 400)], true]
        ];
        const wrong = cases.filter(([name, windows, covered]) => WindowCover.covers(windows, area) !== covered);
        console.log(wrong.length ? "FAIL: " + wrong.map(entry => entry[0]).join(", ") : "PASS: " + cases.length);
        Qt.callLater(Qt.quit); // Not yet connected while loading
    }
}
