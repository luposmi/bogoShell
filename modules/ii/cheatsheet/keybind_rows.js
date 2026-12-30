.pragma library

// QML's JavaScript: no ??= and no flatMap, unlike the Node this is tested with

// Shifted symbols that Hyprland binds need for the custom layout: the same physical key, so with Shift
// they are listed as that key
const UNSHIFTED = { braceleft: "bracketleft", braceright: "bracketright" };
const SHIFT = 1;
const DIRECTIONS = ["left", "right", "up", "down"];

function baseKey(bind) {
    return (bind.modmask & SHIFT) ? (UNSHIFTED[bind.key] ?? bind.key) : bind.key;
}

function isArrow(key) {
    return DIRECTIONS.includes(key.toLowerCase());
}

// Entries with the same modifiers whose texts differ only in what split() takes out, joined by combine().
// split returns { text, value }, or null for entries that stay as they are.
function collapse(entries, split, combine) {
    const parts = entries.map(split);
    const groups = {};
    parts.forEach((part, i) => {
        if (!part)
            return;
        const id = `${entries[i].modmask}|${part.text}`;
        groups[id] = [...(groups[id] ?? []), i];
    });
    const result = [];
    entries.forEach((entry, i) => {
        const group = parts[i] ? groups[`${entry.modmask}|${parts[i].text}`] : [i];
        if (group.length < 2)
            result.push(entry);
        else if (group[0] === i)
            result.push(combine(group.map(index => entries[index]), group.map(index => parts[index].value), parts[i].text));
    });
    return result;
}

// The cheatsheet's rows for Hyprland binds ({ modmask, key, description }) of one category:
// { modmask, text, keys: [{ label, ids, alternative }] }. ids are the Hyprland key names behind a key
// cap, alternative marks the first key of a second way to do the same (H L after the arrows).
// Binds that do the same share a row, and so do the number keys and opposite directions.
function rows(binds, category) {
    const prefix = category ? category + ":" : "";
    let entries = [];
    for (const bind of binds) {
        const text = (bind.description.startsWith(prefix) ? bind.description.slice(prefix.length) : bind.description).trim();
        const key = baseKey(bind);
        const same = entries.find(entry => entry.modmask === bind.modmask && entry.text === text);
        if (!same)
            entries.push({ modmask: bind.modmask, text: text, keys: [key] });
        else if (!same.keys.includes(key))
            same.keys.push(key);
    }

    entries = collapse(entries, entry => {
        if (entry.keys.length !== 1 || !/^\d$/.test(entry.keys[0]))
            return null;
        const number = entry.keys[0] === "0" ? "10" : entry.keys[0];
        const text = entry.text.replace(new RegExp(`\\b${number}\\b`), "\0");
        return text === entry.text ? null : { text: text, value: number };
    }, (group, numbers, text) => ({
        modmask: group[0].modmask,
        text: text.replace("\0", `${numbers[0]}–${numbers[numbers.length - 1]}`),
        range: true,
        keys: group.map(entry => entry.keys[0]),
    }));

    entries = collapse(entries, entry => {
        const match = entry.keys.some(isArrow) ? /\b(left|right|up|down)\b/i.exec(entry.text) : null;
        return match ? { text: entry.text.replace(match[0], "\0"), value: match[0] } : null;
    }, (group, directions, text) => ({
        modmask: group[0].modmask,
        text: text.replace("\0", directions.join("/")),
        keys: group.reduce((keys, entry) => keys.concat(entry.keys), []),
    }));

    return entries.map(entry => {
        if (entry.range) {
            const label = `${entry.keys[0]}…${entry.keys[entry.keys.length - 1]}`;
            return { modmask: entry.modmask, text: entry.text, keys: [{ label: label, ids: entry.keys, alternative: false }] };
        }
        const arrows = entry.keys.filter(isArrow);
        const others = entry.keys.filter(key => !isArrow(key));
        return {
            modmask: entry.modmask,
            text: entry.text,
            keys: [...arrows, ...others].map((key, i) => ({
                label: key,
                ids: [key],
                alternative: i > 0 && (arrows.length === 0 || i === arrows.length),
            })),
        };
    });
}
