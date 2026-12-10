pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland

import qs.modules.common
import qs.modules.common.functions

/**
 * Configs Hyprland
 */
Singleton {
    id: root

    signal reloaded()
    signal optionUpdated(string key, var value)

    property var cachedOptions: ({})

    function toLuaValue(v) {
        if (typeof v === "boolean")
            return v ? "true" : "false";
        if (typeof v === "number")
            return String(v);
        if (v === null || v === undefined)
            return "nil";
        const s = String(v).replace(/\\/g, "\\\\").replace(/"/g, '\\"');
        return `"${s}"`;
    }

    function serializeLuaTable(obj) {
        const parts = [];
        for (const k in obj) {
            if (!obj.hasOwnProperty(k))
                continue;
            const val = obj[k];
            if (val !== null && typeof val === "object")
                parts.push(`${k} = ${serializeLuaTable(val)}`);
            else
                parts.push(`${k} = ${toLuaValue(val)}`);
        }
        return `{ ${parts.join(", ")} }`;
    }

    function entriesToLuaCode(entries) {
        const nested = {};
        for (const key in entries) {
            if (!entries.hasOwnProperty(key))
                continue;
            const segments = key.split(":");
            let cur = nested;
            for (let i = 0; i < segments.length - 1; i++) {
                const seg = segments[i];
                if (!cur[seg] || typeof cur[seg] !== "object")
                    cur[seg] = {};
                cur = cur[seg];
            }
            cur[segments[segments.length - 1]] = entries[key];
        }
        return `hl.config(${serializeLuaTable(nested)})`;
    }

    function updateCache(key, value) {
        const next = Object.assign({}, root.cachedOptions);
        if (value === undefined)
            delete next[key];
        else
            next[key] = value;
        root.cachedOptions = next;
    }

    function set(key: string, value: var) {
        const entries = {};
        entries[key] = value;
        root.setMany(entries);
    }

    function setMany(entries: var) {
        const next = Object.assign({}, root.cachedOptions);
        for (const key in entries) {
            if (!entries.hasOwnProperty(key))
                continue;
            next[key] = entries[key];
        }
        root.cachedOptions = next;
        for (const key in entries) {
            if (entries.hasOwnProperty(key))
                root.optionUpdated(key, entries[key]);
        }
        Quickshell.execDetached(["hyprctl", "eval", root.entriesToLuaCode(entries)]);
    }

    function reset(key: string) {
        root.resetMany([key]);
    }

    function resetMany(keys: list<string>) {
        const next = Object.assign({}, root.cachedOptions);
        for (let i = 0; i < keys.length; i++) {
            delete next[keys[i]];
        }
        root.cachedOptions = next;
        for (let i = 0; i < keys.length; i++) {
            root.optionUpdated(keys[i], undefined);
        }
        Quickshell.execDetached(["hyprctl", "reload", "config-only"]);
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name == "configreloaded") {
                root.reloaded()
            }
        }
    }
}
