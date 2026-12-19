.pragma library

// Parsing of nmcli's terse output (-t) for the Network service. In terse output a colon inside a
// value is escaped as "\:" and a backslash as "\\".

function splitTerse(line) {
    const fields = [];
    let current = "";
    for (let i = 0; i < line.length; i++) {
        const c = line[i];
        if (c === "\\" && i + 1 < line.length) {
            current += line[++i];
        } else if (c === ":") {
            fields.push(current);
            current = "";
        } else {
            current += c;
        }
    }
    fields.push(current);
    return fields;
}

// `nmcli -t -f NAME,UUID,TYPE,AUTOCONNECT,ACTIVE,DEVICE,STATE connection show`
function connections(text) {
    return String(text || "").split("\n").filter(line => line.trim()).map(line => {
        const [name, uuid, type, autoconnect, active, device, state] = splitTerse(line);
        return {
            name: name,
            uuid: uuid,
            type: type,
            autoconnect: autoconnect === "yes",
            active: active === "yes",
            device: device || "",
            state: state || "",
        };
    }).filter(c => c.uuid && c.type !== "loopback");
}

// Lines "<uuid>\t<vpn.data>", vpn.data as `nmcli -g vpn.data` prints it: "key = value, key = value"
function vpnUsernames(text) {
    const result = {};
    for (const line of String(text || "").split("\n")) {
        const tab = line.indexOf("\t");
        if (tab < 0)
            continue;
        const match = line.slice(tab + 1).match(/(?:^|,\s*)username\s*=\s*([^,]*)/);
        if (match && match[1].trim())
            result[line.slice(0, tab)] = match[1].trim();
    }
    return result;
}

// nmcli's error output for a failed `connection up`: a short message, and whether a login is missing
function vpnError(text) {
    const lines = String(text || "").split("\n").map(l => l.trim()).filter(l => l);
    const all = lines.join(" ");
    const needsLogin = /secrets were required|no valid secrets|password|username|auth/i.test(all);
    let message = lines.find(l => l.startsWith("Error:")) ?? lines[lines.length - 1] ?? "Failed";
    message = message.replace(/^Error:\s*/, "").replace(/^Connection activation failed:\s*/, "");
    return { message: message, needsLogin: needsLogin };
}

// The panel's details command: connectivity, then "--- device" with `device show` fields,
// then "--- wifi" with the access point in use (IN-USE,SSID,CHAN,FREQ,SIGNAL,SECURITY)
function details(text) {
    const result = { connectivity: "unknown", details: {}, accessPoint: null };
    let section = "head";
    for (const raw of String(text || "").split("\n")) {
        const line = raw.trim();
        if (!line)
            continue;
        if (line === "--- device") { section = "device"; continue; }
        if (line === "--- wifi") { section = "wifi"; continue; }
        if (section === "head") {
            result.connectivity = line;
        } else if (section === "device") {
            const colon = line.indexOf(":");
            if (colon < 0)
                continue;
            const key = line.slice(0, colon).replace(/\[\d+\]$/, "");
            const value = line.slice(colon + 1);
            const d = result.details;
            if (!value)
                continue;
            if (key === "GENERAL.DEVICE") d.device = value;
            else if (key === "GENERAL.TYPE") d.type = value;
            else if (key === "GENERAL.CONNECTION") d.connection = value;
            else if (key === "IP4.ADDRESS") (d.addresses = d.addresses ?? []).push(value);
            else if (key === "IP4.GATEWAY") d.gateway = value;
            else if (key === "IP4.DNS") (d.dns = d.dns ?? []).push(value);
            else if (key === "IP6.ADDRESS" && !value.startsWith("fe80:")) (d.addresses6 = d.addresses6 ?? []).push(value);
        } else if (section === "wifi" && !result.accessPoint) {
            const [inUse, ssid, channel, frequency, signal, security] = splitTerse(line);
            if (inUse === "*")
                result.accessPoint = {
                    ssid: ssid,
                    channel: Number(channel),
                    frequency: parseInt(frequency),
                    signal: Number(signal),
                    security: security === "--" ? "" : (security || ""),
                };
        }
    }
    return result;
}

// "2.4 GHz" / "5 GHz" / "6 GHz" from a frequency in MHz
function band(frequency) {
    if (!frequency)
        return "";
    if (frequency >= 5925)
        return "6 GHz";
    if (frequency >= 4900)
        return "5 GHz";
    return "2.4 GHz";
}

// The summary line of `ping -q` -> average round trip in ms, -1 if nothing came back
function pingTime(text) {
    const match = String(text || "").match(/=\s*[\d.]+\/([\d.]+)\//);
    return match ? Math.round(Number(match[1])) : -1;
}

// 1234567 -> "1.2 MB/s"
function rate(bytesPerSecond) {
    const value = Math.max(0, bytesPerSecond || 0);
    if (value < 1000)
        return `${Math.round(value)} B/s`;
    if (value < 1000 * 1000)
        return `${(value / 1000).toFixed(value < 10000 ? 1 : 0)} kB/s`;
    return `${(value / 1000 / 1000).toFixed(1)} MB/s`;
}
