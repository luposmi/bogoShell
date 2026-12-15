.pragma library

// Processes the task killer will not end: the compositor, this shell and session services
const PROTECTED = /^(Hyprland|qs|quickshell|systemd|dbus-daemon|dbus-broker.*|pipewire.*|wireplumber|xdg-.*portal.*|gnome-keyring-d.*|kwalletd.*|Xwayland|ssh-agent|gpg-agent|uwsm.*)$/;

// Memory as top prints it with "-e k": KiB, sometimes with a unit when the column overflows
function kib(text) {
    const match = /^([\d.]+)([kmgtp]?)$/i.exec(text);
    if (!match)
        return 0;
    const scale = { "": 1, k: 1, m: 1024, g: 1024 ** 2, t: 1024 ** 3, p: 1024 ** 4 }[match[2].toLowerCase()];
    return parseFloat(match[1]) * scale;
}

// The output of: ps -o pid=,ppid=,comm=; echo "--- $$"; top -b -n 2 (with "-e k")
// The second top frame has the CPU use over its delay, the first one since each process started.
// The probe's own shell (the pid after ---) and its children (ps, top) are left out.
function parse(text) {
    const separator = /\n--- ?(\d*)\n/.exec(text);
    const psText = separator ? text.slice(0, separator.index) : text;
    const topText = separator ? text.slice(separator.index + separator[0].length) : "";
    const probe = separator && separator[1] ? Number(separator[1]) : -1;
    const parents = {};
    const names = {};
    for (const line of psText.split("\n")) {
        const match = /^\s*(\d+)\s+(\d+)\s+(.*)$/.exec(line);
        if (!match)
            continue;
        parents[match[1]] = Number(match[2]);
        names[match[1]] = match[3].trim();
    }
    const frames = topText.split(/^top - /m);
    const frame = frames[frames.length - 1];
    const processes = [];
    let inTable = false;
    for (const line of frame.split("\n")) {
        const fields = line.trim().split(/\s+/);
        if (fields[0] === "PID") {
            inTable = true;
            continue;
        }
        if (!inTable || fields.length < 12 || !/^\d+$/.test(fields[0]))
            continue;
        // Not the probe, and only what ps listed: what started since (another top, short commands)
        // is unknown to the grouping and shows up at the next refresh if it is still there
        if (Number(fields[0]) === probe || parents[fields[0]] === probe || parents[fields[0]] === undefined)
            continue;
        processes.push({
            pid: Number(fields[0]),
            rss: kib(fields[5]),
            cpu: parseFloat(fields[8].replace(",", ".")) || 0,
            name: fields.slice(11).join(" "),
        });
    }
    return { parents: parents, names: names, processes: processes };
}

// One entry per window (its process and all descendants) and per other process.
// windows: Hyprland clients ({ pid, class, title, address }). sortBy: "cpu" or "memory".
function group(parsed, windows, sortBy) {
    const windowByPid = {};
    for (const window of windows) {
        if (window && window.pid > 0 && !windowByPid[window.pid])
            windowByPid[window.pid] = window;
    }
    const groups = {};
    for (const process of parsed.processes) {
        let owner = process.pid;
        let window = null;
        for (let pid = process.pid, steps = 0; pid > 1 && steps < 64; steps++) {
            if (windowByPid[pid]) {
                owner = pid;
                window = windowByPid[pid];
                break;
            }
            if (parsed.parents[pid] === undefined)
                break;
            pid = parsed.parents[pid];
        }
        const key = window ? `window:${owner}` : `process:${process.pid}`;
        if (!groups[key]) {
            const rootName = parsed.names[owner] || process.name;
            groups[key] = {
                key: key,
                pid: owner,
                name: window ? (window.class || rootName) : process.name,
                title: window ? (window.title || "") : "",
                address: window ? window.address : "",
                windowClass: window ? (window.class || "") : "",
                cpu: 0,
                rss: 0,
                count: 0,
                members: [],
                protected: PROTECTED.test(rootName) || PROTECTED.test(process.name),
            };
        }
        const entry = groups[key];
        entry.cpu += process.cpu;
        entry.rss += process.rss;
        entry.count += 1;
        if (!entry.members.includes(process.name))
            entry.members.push(process.name);
    }
    const list = Object.values(groups);
    list.sort((a, b) => sortBy === "memory" ? b.rss - a.rss || b.cpu - a.cpu : b.cpu - a.cpu || b.rss - a.rss);
    return list;
}

// The groups matching every word of the query (case ignored) in their name, window title or
// class, pid or the names of their processes
function filter(groups, query) {
    const words = String(query || "").toLowerCase().split(/\s+/).filter(word => word);
    if (words.length === 0)
        return groups;
    return groups.filter(entry => {
        const text = [entry.name, entry.title, entry.windowClass, String(entry.pid), ...entry.members].join("\n").toLowerCase();
        return words.every(word => text.includes(word));
    });
}
