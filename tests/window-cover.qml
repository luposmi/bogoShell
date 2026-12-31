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
        const cut = [
            ["beside the bar", [box(42, 2, 926, 1196)], false],
            ["cut off by the bar", [box(-327, 8, 926, 1184), box(611, 8, 1301, 1184)], true],
            ["the column before one beside the bar", [box(-888, 8, 926, 1184), box(48, 8, 926, 1184)], false],
            ["scrolled out", [box(-1300, 8, 926, 1184), box(48, 8, 926, 1184)], false]
        ];
        wrong.push(...cut.filter(([name, windows, crosses]) => WindowCover.crosses(windows, 40) !== crosses));
        console.log(wrong.length ? "FAIL: " + wrong.map(entry => entry[0]).join(", ") : "PASS: " + (cases.length + cut.length));
        Qt.callLater(Qt.quit); // Not yet connected while loading
    }
}
