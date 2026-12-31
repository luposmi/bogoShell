.pragma library

const REACH = 3; // px around a window: its border, which Hyprland leaves out of the size, and rounding

// Whether windows (at and size as in hyprctl clients) hide all of area ({ x, y, width, height }).
// Any gap shows what is behind them: around several tiled windows, or beside a narrow column.
function covers(windows, area) {
    const right = area.x + area.width;
    const bottom = area.y + area.height;
    const boxes = windows.map(w => ({
        left: Math.max(area.x, w.at[0] - REACH),
        top: Math.max(area.y, w.at[1] - REACH),
        right: Math.min(right, w.at[0] + w.size[0] + REACH),
        bottom: Math.min(bottom, w.at[1] + w.size[1] + REACH)
    })).filter(box => box.left < box.right && box.top < box.bottom);
    const edges = (from, to, sides) => [...new Set([from, to].concat(...sides))].sort((a, b) => a - b);
    const xs = edges(area.x, right, boxes.map(box => [box.left, box.right]));
    const ys = edges(area.y, bottom, boxes.map(box => [box.top, box.bottom]));
    // Between neighbouring edges a box covers all or nothing
    return xs.slice(1).every((x, i) => ys.slice(1).every((y, j) =>
        boxes.some(box => box.left <= xs[i] && box.right >= x && box.top <= ys[j] && box.bottom >= y)));
}

// Whether a window lies on both sides of the vertical line at x, by more than its border
function crosses(windows, x) {
    return windows.some(w => w.at[0] < x - REACH && w.at[0] + w.size[0] > x + REACH);
}
