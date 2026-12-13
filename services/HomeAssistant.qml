pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import QtWebSockets
import qs.modules.common
import Quickshell

/**
 * Home Assistant lights over the WebSocket API.
 * The URL and the light entity ids come from the config (`homeAssistant.url`, `homeAssistant.lights`);
 * the long-lived access token is kept in the keyring, never in the config.
 * States are pushed by Home Assistant (subscribe_entities), so changes made elsewhere show up at once.
 */
Singleton {
    id: root

    readonly property string url: Config.options.homeAssistant.url
    readonly property var lightIds: Config.options.homeAssistant.lights
    readonly property string token: KeyringStorage.keyringData?.homeAssistant?.token ?? ""
    readonly property bool configured: root.url !== "" && root.token !== ""

    // "idle" (not configured or no one asked), "connecting", "connected", "authFailed", "offline"
    property string status: "idle"
    property string errorText: ""
    property bool wanted: false // Connect only once a widget needs it

    // entity id -> { name, state, brightness (0-1), dimmable, available }
    property var lights: ({})
    // What Home Assistant last reported; "lights" keeps local changes until the lights have settled
    property var reported: ({})
    // entity id -> time until which reports are not shown. Groups report several in-between
    // values while their members follow a command, which made the slider jump while dragging.
    property var heldUntil: ({})
    readonly property int settleTime: 2500
    // entity id -> last brightness (0-1) reported while on
    property var lastOnBrightness: ({})
    // In config order, for lists
    readonly property var lightList: root.lightIds.map(id => Object.assign({ id: id }, root.lights[id] ?? {
        name: id, state: "unknown", brightness: 0, dimmable: false, available: false
    }))

    property int nextId: 1
    property int retryDelay: 2000
    property bool restarting: false // Closing on purpose to reconnect, not a lost connection

    function websocketUrl() {
        const base = root.url.replace(/\/+$/, "");
        return base.replace(/^http(s?):\/\//, (match, secure) => secure ? "wss://" : "ws://") + "/api/websocket";
    }

    function start() {
        root.wanted = true;
        if (!KeyringStorage.loaded)
            KeyringStorage.fetchKeyringData();
        if (root.status !== "connected" && root.status !== "connecting")
            root.reconnect();
    }

    function reconnect() {
        retryTimer.stop();
        if (!root.wanted || !root.configured) {
            root.status = "idle";
            root.restarting = false;
            socket.active = false;
            return;
        }
        root.status = "connecting";
        root.errorText = "";
        if (socket.status === WebSocket.Open || socket.status === WebSocket.Connecting) {
            // Open the new connection once the old one has closed
            root.restarting = true;
            socket.active = false;
            return;
        }
        root.openSocket();
    }

    function openSocket() {
        socket.active = false;
        socket.url = root.websocketUrl();
        socket.active = true;
    }

    function saveToken(token) {
        root.wanted = true;
        KeyringStorage.setNestedField(["homeAssistant", "token"], token.trim());
    }

    function send(message) {
        if (root.status !== "connected" && message.type !== "auth")
            return -1;
        if (message.type !== "auth")
            message.id = root.nextId++;
        socket.sendTextMessage(JSON.stringify(message));
        return message.id ?? 0;
    }

    function callLight(entityId, service, data) {
        root.send({
            type: "call_service",
            domain: "light",
            service: service,
            service_data: data ?? {},
            target: { entity_id: entityId }
        });
    }

    function toggle(entityId) {
        const light = root.lights[entityId];
        const turnOn = light?.state !== "on";
        root.cancelPending(entityId); // a brightness change still waiting would undo the toggle
        // Lights report no brightness while off; Home Assistant turns them on at their previous level
        const last = root.lastOnBrightness[entityId];
        if (!turnOn || last !== undefined || !light?.dimmable) {
            root.hold(entityId);
            root.updateLight(entityId, { state: turnOn ? "on" : "off", brightness: turnOn ? (last ?? 1) : 0 });
        }
        root.callLight(entityId, turnOn ? "turn_on" : "turn_off");
    }

    function hold(entityId) {
        root.heldUntil[entityId] = Date.now() + root.settleTime;
        settleTimer.restart();
    }
    Timer {
        id: settleTimer
        interval: root.settleTime + 50
        onTriggered: {
            const now = Date.now();
            const next = Object.assign({}, root.lights);
            let stillHeld = false;
            for (const entityId in root.heldUntil) {
                if (root.heldUntil[entityId] > now) {
                    stillHeld = true;
                    continue;
                }
                delete root.heldUntil[entityId];
                if (root.reported[entityId])
                    next[entityId] = root.reported[entityId];
            }
            root.lights = next;
            if (stillHeld)
                settleTimer.restart();
        }
    }

    // Brightness 0-1; 0 turns the light off. Changes while dragging are sent at most every 150 ms.
    property var pendingBrightness: ({})
    // send = false only shows the value (e.g. while dragging a group's slider)
    function setBrightness(entityId, value, send = true) {
        const clamped = Math.max(0, Math.min(1, value));
        root.hold(entityId);
        root.updateLight(entityId, { brightness: clamped, state: clamped > 0 ? "on" : "off" }); // optimistic
        if (!send)
            return;
        const delay = root.brightnessDelays[entityId] ?? 0;
        if (delay > 0) {
            // Sent once the value has not changed for "delay" ms: one command instead of one per step
            root.delayedBrightness[entityId] = { value: clamped, due: Date.now() + delay };
            root.armDelayed();
            return;
        }
        root.pendingBrightness[entityId] = clamped;
        if (!brightnessThrottle.running) {
            root.flushBrightness();
            brightnessThrottle.start();
        }
    }
    function sendBrightness(entityId, value) {
        if (value <= 0)
            root.callLight(entityId, "turn_off");
        else
            root.callLight(entityId, "turn_on", { brightness_pct: Math.max(1, Math.round(value * 100)) });
    }
    function flushBrightness() {
        for (const entityId in root.pendingBrightness)
            root.sendBrightness(entityId, root.pendingBrightness[entityId]);
        root.pendingBrightness = {};
    }

    readonly property var brightnessDelays: Config.options.homeAssistant.brightnessDelays ?? ({})
    property var delayedBrightness: ({}) // entity id -> { value, due }
    function armDelayed() {
        const dues = Object.values(root.delayedBrightness).map(entry => entry.due);
        if (dues.length === 0) {
            delayedTimer.stop();
            return;
        }
        delayedTimer.interval = Math.max(1, Math.min(...dues) - Date.now());
        delayedTimer.restart();
    }
    function cancelPending(entityId) {
        delete root.pendingBrightness[entityId];
        delete root.delayedBrightness[entityId];
        root.armDelayed();
    }
    Timer {
        id: delayedTimer
        onTriggered: {
            const now = Date.now();
            for (const entityId in root.delayedBrightness) {
                const entry = root.delayedBrightness[entityId];
                if (entry.due > now)
                    continue;
                delete root.delayedBrightness[entityId];
                root.hold(entityId); // let the light settle from now on
                root.sendBrightness(entityId, entry.value);
            }
            root.armDelayed();
        }
    }
    Timer {
        id: brightnessThrottle
        interval: 150
        onTriggered: {
            if (Object.keys(root.pendingBrightness).length > 0) {
                root.flushBrightness();
                brightnessThrottle.start();
            }
        }
    }

    function updateLight(entityId, changes) {
        const next = Object.assign({}, root.lights);
        next[entityId] = Object.assign({}, next[entityId] ?? {}, changes);
        root.lights = next;
    }

    // subscribe_entities uses a compact format: s = state, a = attributes
    function lightFrom(entityId, state, attributes) {
        const modes = attributes.supported_color_modes ?? [];
        return {
            name: attributes.friendly_name ?? entityId,
            state: state,
            available: state !== "unavailable" && state !== "unknown",
            brightness: state === "on" ? (attributes.brightness ?? 255) / 255 : 0,
            dimmable: modes.some(mode => mode !== "onoff"),
            isGroup: Array.isArray(attributes.group_entities ?? attributes.entity_id),
            attributes: attributes
        };
    }

    function handleEntities(event) {
        const next = Object.assign({}, root.reported);
        for (const entityId in (event.a ?? {})) {
            const entity = event.a[entityId];
            next[entityId] = root.lightFrom(entityId, entity.s, entity.a ?? {});
        }
        for (const entityId in (event.c ?? {})) {
            const change = event.c[entityId];
            const previous = next[entityId];
            const attributes = Object.assign({}, previous?.attributes ?? {}, change["+"]?.a ?? {});
            for (const removed of (change["-"]?.a ?? []))
                delete attributes[removed];
            next[entityId] = root.lightFrom(entityId, change["+"]?.s ?? previous?.state ?? "unknown", attributes);
        }
        for (const entityId of (event.r ?? []))
            delete next[entityId];
        root.reported = next;
        for (const entityId in next) {
            if (next[entityId].state === "on" && next[entityId].attributes?.brightness != null)
                root.lastOnBrightness[entityId] = next[entityId].brightness;
        }
        const shown = Object.assign({}, root.lights);
        for (const entityId of [...Object.keys(event.a ?? {}), ...Object.keys(event.c ?? {}), ...(event.r ?? [])]) {
            if ((root.heldUntil[entityId] ?? 0) > Date.now())
                continue;
            if (next[entityId])
                shown[entityId] = next[entityId];
            else
                delete shown[entityId];
        }
        root.lights = shown;
    }

    function handleMessage(text) {
        let message;
        try {
            message = JSON.parse(text);
        } catch (e) {
            return;
        }
        switch (message.type) {
        case "auth_required":
            socket.sendTextMessage(JSON.stringify({ type: "auth", access_token: root.token }));
            break;
        case "auth_ok":
            root.status = "connected";
            root.retryDelay = 2000;
            root.send({ type: "subscribe_entities", entity_ids: root.lightIds });
            break;
        case "auth_invalid":
            root.status = "authFailed";
            root.errorText = message.message ?? "";
            console.warn("[HomeAssistant] Token rejected:", root.errorText);
            root.wanted = false; // Retrying with the same token cannot help
            socket.active = false;
            break;
        case "event":
            root.handleEntities(message.event ?? {});
            break;
        case "result":
            if (message.success === false) {
                root.errorText = message.error?.message ?? "";
                console.warn("[HomeAssistant] Request failed:", root.errorText);
            }
            break;
        }
    }

    WebSocket {
        id: socket
        active: false
        onTextMessageReceived: message => root.handleMessage(message)
        onStatusChanged: {
            if (socket.status === WebSocket.Error || socket.status === WebSocket.Closed) {
                if (root.restarting) {
                    root.restarting = false;
                    root.openSocket();
                    return;
                }
                if (socket.status === WebSocket.Error) {
                    root.errorText = socket.errorString;
                    console.warn("[HomeAssistant] Connection error:", socket.errorString);
                }
                if (root.status !== "authFailed" && root.wanted && root.configured) {
                    root.status = "offline";
                    retryTimer.interval = root.retryDelay;
                    retryTimer.restart();
                    root.retryDelay = Math.min(root.retryDelay * 2, 60000);
                }
            }
        }
    }

    Timer {
        id: retryTimer
        onTriggered: root.reconnect()
    }

    // Detects connections that died without a close frame (suspend, network change)
    Timer {
        interval: 30000
        repeat: true
        running: root.status === "connected"
        onTriggered: root.send({ type: "ping" })
    }

    // Deferred: "configured" is a binding on these and may not have updated yet when the handler runs
    onTokenChanged: if (root.wanted) Qt.callLater(root.reconnect)
    onUrlChanged: if (root.wanted) Qt.callLater(root.reconnect)
    onLightIdsChanged: if (root.wanted) Qt.callLater(root.reconnect)
}
