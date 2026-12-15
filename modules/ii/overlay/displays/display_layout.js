.pragma library

// Monitor layouts for the displays widget: read from `hyprctl -j monitors all`, edited as plain
// entries and written back as hl.monitor rules. Positions and sizes are logical pixels (Hyprland's
// layout coordinates: the mode divided by the scale, width and height swapped when rotated by 90°).

const SCALES = [1, 1.25, 1.333333, 1.5, 1.6, 1.75, 2, 2.5, 3];
const TRANSFORM_NAMES = ["0°", "90°", "180°", "270°", "0° flipped", "90° flipped", "180° flipped", "270° flipped"];

function parseMode(text) {
    const match = /^(\d+)x(\d+)@([\d.]+)/.exec(String(text));
    return match ? { width: Number(match[1]), height: Number(match[2]), refresh: Number(match[3]) } : null;
}

function modeText(mode) {
    return `${mode.width}x${mode.height}@${mode.refresh.toFixed(2)}`;
}

// A monitor's identity across ports: make, model and serial (a port name is only a fallback)
function monitorId(monitor) {
    const id = [monitor.make, monitor.model, monitor.serial].filter(part => part).join(" ").trim();
    return id || monitor.description || monitor.name;
}

function fromHyprland(monitors) {
    const byId = {};
    for (const monitor of monitors)
        byId[monitor.id] = monitor.name;
    const entries = monitors.map(monitor => {
        const modes = (monitor.availableModes || []).map(parseMode).filter(mode => mode);
        const current = monitor.width > 0 ? { width: monitor.width, height: monitor.height, refresh: monitor.refreshRate } : modes[0];
        // The listed mode closest to the current one: its refresh rate is the one to ask for
        const listed = modes.filter(mode => current && mode.width === current.width && mode.height === current.height)
            .sort((a, b) => Math.abs(a.refresh - current.refresh) - Math.abs(b.refresh - current.refresh))[0];
        const mirrorOf = monitor.mirrorOf && monitor.mirrorOf !== "none" ? (byId[monitor.mirrorOf] ?? byId[Number(monitor.mirrorOf)] ?? "") : "";
        return {
            id: monitorId(monitor),
            name: monitor.name,
            description: monitor.description || monitor.name,
            modes: modes.length > 0 ? modes : (current ? [current] : []),
            mode: Object.assign({}, listed || current || { width: 1920, height: 1080, refresh: 60 }), // A copy: not one of modes
            x: monitor.x,
            y: monitor.y,
            scale: monitor.scale > 0 ? monitor.scale : 1,
            transform: monitor.transform || 0,
            disabled: !!monitor.disabled,
            mirror: mirrorOf,
            // Kept as they are: the widget does not edit them, a rule without them could reset them
            bitdepth: /2101010/.test(monitor.currentFormat || "") ? 10 : 0,
            cm: monitor.colorManagementPreset || "",
        };
    });
    // Two monitors of the same make and model without a serial: tell them apart by port
    for (const entry of entries) {
        if (entries.filter(other => other.id === entry.id).length > 1)
            entry.id = `${entry.id} @${entry.name}`;
    }
    return entries;
}

function clone(entries) {
    return entries.map(entry => Object.assign({}, entry, { mode: Object.assign({}, entry.mode) }));
}

// Shown in the layout: enabled and not mirroring another monitor
function placed(entry) {
    return !entry.disabled && !entry.mirror;
}

function logicalSize(entry) {
    const width = Math.round(entry.mode.width / entry.scale);
    const height = Math.round(entry.mode.height / entry.scale);
    return entry.transform % 2 === 1 ? { width: height, height: width } : { width: width, height: height };
}

function rect(entry, position) {
    const size = logicalSize(entry);
    const at = position || entry;
    return { x: at.x, y: at.y, width: size.width, height: size.height };
}

function overlaps(a, b) {
    return a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
}

// Places next to the other placed monitors: on each side, aligned to the start, center or end
function candidates(entries, index) {
    const entry = entries[index];
    const size = logicalSize(entry);
    const others = entries.filter((other, i) => i !== index && placed(other)).map(other => rect(other));
    if (others.length === 0)
        return [{ x: 0, y: 0 }];
    const spots = [];
    for (const other of others) {
        const ys = [other.y, other.y + Math.round((other.height - size.height) / 2), other.y + other.height - size.height];
        const xs = [other.x, other.x + Math.round((other.width - size.width) / 2), other.x + other.width - size.width];
        for (const y of ys) {
            spots.push({ x: other.x + other.width, y: y });
            spots.push({ x: other.x - size.width, y: y });
        }
        for (const x of xs) {
            spots.push({ x: x, y: other.y + other.height });
            spots.push({ x: x, y: other.y - size.height });
        }
    }
    const free = spots.filter(spot => others.every(other => !overlaps(rect(entry, spot), other)));
    const unique = [];
    for (const spot of free) {
        if (!unique.some(other => other.x === spot.x && other.y === spot.y))
            unique.push(spot);
    }
    return unique;
}

function nearest(spots, point) {
    let best = null;
    let bestDistance = Infinity;
    for (const spot of spots) {
        const distance = Math.hypot(spot.x - point.x, spot.y - point.y);
        if (distance < bestDistance) {
            best = spot;
            bestDistance = distance;
        }
    }
    return best;
}

// The top left of the placed monitors at 0,0
function normalize(entries) {
    const shown = entries.filter(placed);
    if (shown.length === 0)
        return entries;
    const minX = Math.min(...shown.map(entry => entry.x));
    const minY = Math.min(...shown.map(entry => entry.y));
    for (const entry of shown) {
        entry.x -= minX;
        entry.y -= minY;
    }
    return entries;
}

// Puts the monitor on the free spot nearest to the given point (a drop, or where it is now)
function snap(entries, index, point) {
    const result = clone(entries);
    const spot = nearest(candidates(result, index), point || result[index]);
    if (spot) {
        result[index].x = spot.x;
        result[index].y = spot.y;
    }
    return normalize(result);
}

// Moves the monitor to the next free spot in a direction ("left", "right", "up" or "down")
function move(entries, index, direction) {
    const entry = entries[index];
    const size = logicalSize(entry);
    const center = { x: entry.x + size.width / 2, y: entry.y + size.height / 2 };
    const horizontal = direction === "left" || direction === "right";
    const sign = direction === "right" || direction === "down" ? 1 : -1;
    let best = null;
    let bestScore = Infinity;
    for (const spot of candidates(entries, index)) {
        const along = horizontal ? spot.x + size.width / 2 - center.x : spot.y + size.height / 2 - center.y;
        const across = horizontal ? spot.y + size.height / 2 - center.y : spot.x + size.width / 2 - center.x;
        if (along * sign < 1)
            continue;
        const score = along * sign + 3 * Math.abs(across); // Staying in line counts more than distance
        if (score < bestScore) {
            best = spot;
            bestScore = score;
        }
    }
    if (!best)
        return entries;
    const result = clone(entries);
    result[index].x = best.x;
    result[index].y = best.y;
    return normalize(result);
}

// Changes one monitor (mode, scale, rotation, ...) and moves it to the nearest free spot if it
// now overlaps another one
function update(entries, index, changes) {
    const result = clone(entries);
    Object.assign(result[index], changes);
    if (changes.mirror === "" && entries[index].mirror || changes.disabled === false && entries[index].disabled) {
        // Back in the layout: at the right end
        const right = Math.max(0, ...result.filter((other, i) => i !== index && placed(other)).map(other => other.x + logicalSize(other).width));
        return snap(result, index, { x: right + 100000, y: 0 });
    }
    if (!placed(result[index]))
        return normalize(result);
    const own = rect(result[index]);
    const blocked = result.some((other, i) => i !== index && placed(other) && overlaps(own, rect(other)));
    return blocked ? snap(result, index, result[index]) : normalize(result);
}

// The modes of a resolution, highest refresh rate first; the resolutions, largest first
function resolutions(entry) {
    const seen = [];
    for (const mode of entry.modes.slice().sort((a, b) => b.width * b.height - a.width * a.height || b.width - a.width)) {
        if (!seen.some(other => other.width === mode.width && other.height === mode.height))
            seen.push({ width: mode.width, height: mode.height });
    }
    return seen;
}

function refreshRates(entry, width, height) {
    return entry.modes.filter(mode => mode.width === width && mode.height === height)
        .map(mode => mode.refresh).sort((a, b) => b - a)
        .filter((rate, i, rates) => i === 0 || Math.abs(rates[i - 1] - rate) > 0.01);
}

function cycle(list, current, step, same) {
    const index = list.findIndex(item => same(item, current));
    return list[((index < 0 ? 0 : index + step) % list.length + list.length) % list.length];
}

function cycleResolution(entries, index, step) {
    const entry = entries[index];
    const next = cycle(resolutions(entry), entry.mode, step, (a, b) => a.width === b.width && a.height === b.height);
    if (!next)
        return entries;
    const rates = refreshRates(entry, next.width, next.height);
    const refresh = rates.find(rate => Math.abs(rate - entry.mode.refresh) < 0.5) ?? rates[0];
    return update(entries, index, { mode: { width: next.width, height: next.height, refresh: refresh } });
}

function cycleRefresh(entries, index, step) {
    const entry = entries[index];
    const rates = refreshRates(entry, entry.mode.width, entry.mode.height);
    if (rates.length === 0)
        return entries;
    const refresh = cycle(rates, entry.mode.refresh, step, (a, b) => Math.abs(a - b) < 0.01);
    return update(entries, index, { mode: { width: entry.mode.width, height: entry.mode.height, refresh: refresh } });
}

function cycleScale(entries, index, step) {
    const entry = entries[index];
    return update(entries, index, { scale: cycle(SCALES, entry.scale, step, (a, b) => Math.abs(a - b) < 0.01) });
}

function rotate(entries, index) {
    const entry = entries[index];
    return update(entries, index, { transform: entry.transform >= 4 ? 4 + (entry.transform + 1) % 4 : (entry.transform + 1) % 4 });
}

// Monitors that show a picture of their own
function shownCount(entries) {
    return entries.filter(placed).length;
}

function toggleDisabled(entries, index) {
    const entry = entries[index];
    if (!entry.disabled && placed(entry) && shownCount(entries) <= 1)
        return entries; // The last one with a picture of its own stays on
    const result = update(entries, index, { disabled: !entry.disabled, mirror: "" });
    // Monitors that mirrored it mirror nothing now
    return entry.disabled ? result : result.map((other, i) => other.mirror === entry.name ? update(result, i, { mirror: "" })[i] : other);
}

// Cycles what the monitor mirrors: nothing, then each other placed monitor
function cycleMirror(entries, index) {
    const entry = entries[index];
    const targets = ["", ...entries.filter((other, i) => i !== index && placed(other)).map(other => other.name)];
    const next = cycle(targets, entry.mirror, 1, (a, b) => a === b);
    if (next !== "" && placed(entry) && shownCount(entries) <= 1)
        return entries;
    if (next !== "" && entries.some(other => other.mirror === entry.name))
        return entries; // A monitor others mirror cannot mirror itself
    return update(entries, index, { mirror: next, disabled: false });
}

// Presets: all side by side in the current order (left to right), all mirroring the first, one only
function extend(entries) {
    let result = clone(entries).map(entry => Object.assign(entry, { disabled: false, mirror: "" }));
    result.sort((a, b) => a.x - b.x || a.y - b.y);
    let x = 0;
    for (const entry of result) {
        entry.x = x;
        entry.y = 0;
        x += logicalSize(entry).width;
    }
    const order = result.map(entry => entry.name);
    return entries.map(entry => result[order.indexOf(entry.name)]);
}

function mirrorAll(entries, index) {
    return normalize(clone(entries).map((entry, i) => Object.assign(entry, i === index
        ? { disabled: false, mirror: "" } : { disabled: false, mirror: entries[index].name })));
}

function only(entries, index) {
    return normalize(clone(entries).map((entry, i) => Object.assign(entry, { disabled: i !== index, mirror: "" })));
}

function sameEntry(entry, other) {
    return !!other && entry.disabled === other.disabled && (entry.disabled || (
        entry.mirror === other.mirror && entry.mode.width === other.mode.width && entry.mode.height === other.mode.height
        && Math.abs(entry.mode.refresh - other.mode.refresh) < 0.5 && Math.abs(entry.scale - other.scale) < 0.01
        && entry.transform === other.transform && (entry.mirror !== "" || (entry.x === other.x && entry.y === other.y))));
}

function same(a, b) {
    if (!a || !b || a.length !== b.length)
        return false;
    return a.every(entry => sameEntry(entry, b.find(item => item.id === entry.id)));
}

function luaString(text) {
    return JSON.stringify(String(text)); // A JSON string is a valid Lua string for these characters
}

// hl.monitor rules with every field (a field left out keeps its old value), for the monitors that
// differ from current (all without it)
function toLua(entries, current) {
    const changed = entries.filter(entry => !current || !sameEntry(entry, current.find(item => item.id === entry.id)));
    entries = changed;
    const rules = entries.map(entry => {
        const fields = [
            `output = ${luaString(entry.name)}`,
            `mode = ${luaString(modeText(entry.mode))}`,
            `position = ${luaString(`${Math.round(entry.x)}x${Math.round(entry.y)}`)}`,
            `scale = ${Number(entry.scale.toFixed(6))}`,
            `transform = ${entry.transform}`,
            `disabled = ${entry.disabled}`,
            `mirror = ${luaString(entry.mirror)}`,
        ];
        if (entry.bitdepth)
            fields.push(`bitdepth = ${entry.bitdepth}`);
        if (entry.cm)
            fields.push(`cm = ${luaString(entry.cm)}`);
        return `hl.monitor({ ${fields.join(", ")} })`;
    });
    // Monitors that get a picture first, mirrors and disabled ones after
    const order = entries.map((entry, i) => i).sort((a, b) => Number(!placed(entries[a])) - Number(!placed(entries[b])));
    return order.map(i => rules[i]).join("\n") + "\nreturn \"ok\"";
}

// Profiles: one per set of connected monitors, stored by monitor id (ports can change)
function profileKey(entries) {
    return entries.map(entry => entry.id).sort().join("\n");
}

function toProfile(entries) {
    const nameToId = {};
    for (const entry of entries)
        nameToId[entry.name] = entry.id;
    return entries.map(entry => ({
        id: entry.id,
        mode: Object.assign({}, entry.mode),
        x: entry.x,
        y: entry.y,
        scale: entry.scale,
        transform: entry.transform,
        disabled: entry.disabled,
        mirror: entry.mirror ? (nameToId[entry.mirror] ?? "") : "",
    }));
}

// The current monitors with a profile's settings (by id); null when the profile does not fit
function fromProfile(entries, profile) {
    if (!profile || profile.length !== entries.length)
        return null;
    const idToName = {};
    for (const entry of entries)
        idToName[entry.id] = entry.name;
    const result = clone(entries);
    for (const entry of result) {
        const saved = profile.find(item => item.id === entry.id);
        if (!saved)
            return null;
        Object.assign(entry, {
            mode: Object.assign({}, saved.mode),
            x: saved.x,
            y: saved.y,
            scale: saved.scale,
            transform: saved.transform,
            disabled: saved.disabled,
            mirror: saved.mirror ? (idToName[saved.mirror] ?? "") : "",
        });
    }
    return shownCount(result) > 0 ? result : null;
}

function transformName(transform) {
    return TRANSFORM_NAMES[transform] ?? `${transform}`;
}
