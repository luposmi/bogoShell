.pragma library

// KVV journey planner (EFA, rapidJSON output): request URLs and parsing into plain lists for the
// departures widget and the bar. Times are milliseconds since the epoch (EFA sends UTC).

function query(params) {
    return Object.keys(params).map(key => `${key}=${encodeURIComponent(params[key])}`).join("&");
}

function stopsUrl(base, text) {
    return `${base}/XSLT_STOPFINDER_REQUEST?` + query({
        outputFormat: "rapidJSON", type_sf: "any", name_sf: text, anyObjFilter_sf: 2, anyMaxSizeHitList: 8,
    });
}

function departuresUrl(base, stopId, limit) {
    return `${base}/XSLT_DM_REQUEST?` + query({
        outputFormat: "rapidJSON", type_dm: "any", name_dm: stopId, mode: "direct", useRealtime: 1,
        limit: limit || 12, useAllStops: 1,
    });
}

function tripsUrl(base, fromId, toId, count) {
    return `${base}/XSLT_TRIP_REQUEST2?` + query({
        outputFormat: "rapidJSON", type_origin: "any", name_origin: fromId, type_destination: "any",
        name_destination: toId, useRealtime: 1, calcNumberOfTrips: count || 4,
    });
}

// Stops only (anyObjFilter 2), best first
function parseStops(data) {
    return (data?.locations ?? []).filter(location => location.type === "stop")
        .sort((a, b) => (b.matchQuality ?? 0) - (a.matchQuality ?? 0)).map(location => ({
        id: location.id,
        name: location.name,
        place: location.parent?.name ?? "",
        short: location.disassembledName || location.name,
    }));
}

function time(text) {
    const value = Date.parse(text || "");
    return Number.isFinite(value) ? value : null;
}

// EFA product classes: 0 train, 1 S-Bahn, 2 U-Bahn, 3 Stadtbahn, 4 tram, 5-7 bus, 13-16 trains
function mode(transportation) {
    const productClass = transportation?.product?.class;
    if (productClass === undefined || productClass >= 97)
        return "walk";
    if (productClass === 1)
        return "sbahn";
    if (productClass === 2 || productClass === 3 || productClass === 4)
        return "tram";
    if (productClass >= 5 && productClass <= 7 || productClass === 10)
        return "bus";
    return "train";
}

function lineName(transportation) {
    const number = String(transportation?.number ?? transportation?.disassembledName ?? "").trim();
    return number.replace(/^(S|RE|RB|IC|ICE|EC|IRE|MEX)\s+(\d)/, "$1$2"); // "RE 1" -> "RE1"
}

function cancelled(event) {
    const status = event?.realtimeStatus ?? [];
    return event?.isCancelled === true || status.includes("TRIP_CANCELLED") || status.includes("STOP_CANCELLED");
}

function stripHtml(html) {
    return String(html || "").replace(/<br\s*\/?>/gi, "\n").replace(/<\/p>/gi, "\n").replace(/<[^>]+>/g, "")
        .replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/&auml;/g, "ä").replace(/&ouml;/g, "ö")
        .replace(/&uuml;/g, "ü").replace(/&Auml;/g, "Ä").replace(/&Ouml;/g, "Ö").replace(/&Uuml;/g, "Ü")
        .replace(/&szlig;/g, "ß").replace(/&quot;/g, "\"").replace(/&#?\w+;/g, "")
        .split("\n").map(line => line.trim()).filter(line => line).join("\n");
}

// Disruption notices: a headline and its text, without duplicates
function notices(infos) {
    const result = [];
    for (const info of infos ?? []) {
        for (const link of info.infoLinks ?? [info]) {
            const title = (link.subtitle || link.urlText || link.title || "").trim();
            if (title && !result.some(notice => notice.title === title))
                result.push({ title: title, lines: (link.title || "").trim(), text: stripHtml(link.htmlText || link.content) });
        }
    }
    return result;
}

// "Gleis 22" -> "22", "Bstg. B" -> "B"
function platformName(text) {
    return String(text || "").replace(/^(Gleis|Gl\.|Bstg\.?|Bussteig|Steig)\s*/i, "").trim();
}

function platform(location) {
    const properties = location?.properties ?? {};
    return {
        actual: platformName(properties.platformName || properties.platform),
        planned: platformName(properties.plannedPlatformName),
    };
}

function delayMinutes(planned, estimated) {
    return planned !== null && estimated !== null ? Math.round((estimated - planned) / 60000) : null;
}

// EFA often identifies a platform instead of the stop. Platform changes must not break a pin.
function identity(location, transport) {
    const stop = location?.parent?.type === "stop" ? location.parent : location;
    const props = transport?.properties ?? {};
    return {
        stopId: stop?.type === "stop" ? stop.id : stop?.properties?.stopId,
        stopName: stop?.name ?? "",
        directionId: transport?.destination?.id,
        realtimeId: props.RealtimeTripId,
        avmsId: props.AVMSTripID,
        tripCode: props.tripCode,
    };
}

// Project a journey onto its first actual ride. Its later transfers and walking time
// have no bearing on the identity or countdown of the train being boarded.
function boarding(item, source) {
    const ride = item.legs?.find(leg => !leg.walk);
    if (item.legs && (!ride || ride.departurePlanned == null))
        return null;
    const event = ride ? Object.assign({}, ride.identity, {
        line: ride.line, mode: ride.mode, destination: ride.towards,
        planned: ride.departurePlanned, estimated: ride.departureEstimated,
        delay: ride.departureDelay, platform: ride.fromPlatform, platformChanged: ride.fromPlatformChanged,
        notices: ride.notices, cancelled: ride.cancelled,
    }) : item;
    return Object.assign({}, event, { stopId: event.stopId || source.id, stopName: event.stopName || source.name, source });
}

function normalized(value) {
    return String(value ?? "").trim().toLowerCase().replace(/\s+/g, " ");
}

function sameDeparture(a, b) {
    // Include the planned occurrence even for a strong ID. Codes are reused across
    // service days and a circular trip can visit its boarding stop more than once.
    if (!a || !b || !a.stopId || a.stopId !== b.stopId || a.planned == null || a.planned !== b.planned)
        return false;
    let strong = false;
    for (const field of ["realtimeId", "avmsId"]) {
        if (a[field] && b[field]) {
            if (a[field] !== b[field])
                return false;
            strong = true;
        }
    }
    if (strong)
        return true;
    if (!a.line || normalized(a.line) !== normalized(b.line))
        return false;
    if (a.tripCode != null && b.tripCode != null)
        return String(a.tripCode) === String(b.tripCode);
    if (a.directionId && b.directionId)
        return a.directionId === b.directionId;
    return !!a.destination && normalized(a.destination) === normalized(b.destination);
}

function boardings(items, source) {
    const result = [];
    for (const item of items) {
        const event = boarding(item, source);
        // Different transfer choices can use the very same first train.
        if (event && (!item.legs || !result.some(other => sameDeparture(other, event))))
            result.push(event);
    }
    return result;
}

function departureTime(event) {
    return event.estimated ?? event.planned;
}

function minutesLeft(event, now) {
    return Math.max(0, Math.floor((departureTime(event) - now) / 60000));
}

function updatePin(pin, items) {
    const source = pin.watchKey === pin.source.key ? pin.source : { id: pin.stopId, name: pin.stopName };
    let matches = boardings(items ?? [], source).filter(event => sameDeparture(pin, event));
    // A second service at the same time may have no live IDs. Prefer an explicit
    // match, but never choose between equally plausible candidates by list order.
    for (const field of ["realtimeId", "avmsId", "tripCode"]) {
        if (pin[field] != null && matches.length > 1) {
            const exact = matches.filter(event => event[field] != null && String(event[field]) === String(pin[field]));
            if (exact.length)
                matches = exact;
        }
    }
    if (matches.length !== 1) {
        const fallback = items && pin.watchKey.startsWith("route:") && pin.stopId;
        return Object.assign({}, pin, { stale: true, watchKey: fallback ? stationKey(pin.stopId) : pin.watchKey });
    }
    const event = matches[0];
    const lostEstimate = event.estimated == null && pin.estimated != null;
    return Object.assign({}, pin, {
        estimated: lostEstimate ? pin.estimated : event.estimated,
        delay: lostEstimate ? pin.delay : event.delay, stale: lostEstimate,
        platform: event.platform || pin.platform, platformChanged: event.platform ? event.platformChanged : pin.platformChanged,
        cancelled: event.cancelled, notices: event.notices,
        realtimeId: pin.realtimeId || event.realtimeId, avmsId: pin.avmsId || event.avmsId,
        tripCode: pin.tripCode ?? event.tripCode,
    });
}

function parseDepartures(data) {
    return (data?.stopEvents ?? []).map(event => {
        const transportation = event.transportation ?? {};
        const planned = time(event.departureTimePlanned);
        const estimated = time(event.departureTimeEstimated);
        const where = platform(event.location);
        return Object.assign(identity(event.location, transportation), {
            key: `${transportation.id ?? lineName(transportation)}@${event.departureTimePlanned}`,
            line: lineName(transportation),
            mode: mode(transportation),
            destination: transportation.destination?.name ?? "",
            platform: where.actual,
            platformChanged: !!where.planned && where.actual !== where.planned,
            planned: planned,
            estimated: estimated,
            delay: delayMinutes(planned, estimated),
            cancelled: cancelled(event),
            notices: notices(event.infos),
        });
    }).filter(departure => departure.planned !== null);
}

function parseLeg(leg) {
    const transportation = leg.transportation ?? null;
    const legMode = mode(transportation);
    const departurePlanned = time(leg.origin?.departureTimePlanned);
    const departureEstimated = time(leg.origin?.departureTimeEstimated);
    const arrivalPlanned = time(leg.destination?.arrivalTimePlanned);
    const arrivalEstimated = time(leg.destination?.arrivalTimeEstimated);
    const from = platform(leg.origin);
    const to = platform(leg.destination);
    return {
        identity: identity(leg.origin, transportation),
        departureEstimated: departureEstimated,
        mode: legMode,
        walk: legMode === "walk",
        line: legMode === "walk" ? "" : lineName(transportation),
        towards: transportation?.destination?.name ?? "",
        from: leg.origin?.parent?.name ?? leg.origin?.name ?? "",
        to: leg.destination?.parent?.name ?? leg.destination?.name ?? "",
        fromPlatform: from.actual,
        fromPlatformChanged: !!from.planned && from.actual !== from.planned,
        toPlatform: to.actual,
        departure: departureEstimated ?? departurePlanned,
        departurePlanned: departurePlanned,
        departureDelay: delayMinutes(departurePlanned, departureEstimated),
        arrival: arrivalEstimated ?? arrivalPlanned,
        arrivalPlanned: arrivalPlanned,
        arrivalDelay: delayMinutes(arrivalPlanned, arrivalEstimated),
        duration: Math.round((leg.duration ?? 0) / 60),
        cancelled: cancelled(leg),
        notices: notices(leg.infos),
    };
}

function parseTrips(data) {
    return (data?.journeys ?? []).map(journey => {
        const legs = (journey.legs ?? []).map(parseLeg);
        const rides = legs.filter(leg => !leg.walk);
        const first = rides[0] ?? legs[0];
        const last = rides[rides.length - 1] ?? legs[legs.length - 1];
        // Walking before the first ride counts into the departure: the trip starts at the stop
        const allNotices = [];
        for (const leg of legs) {
            for (const notice of leg.notices) {
                if (!allNotices.some(other => other.title === notice.title))
                    allNotices.push(notice);
            }
        }
        return {
            key: legs.map(leg => `${leg.line}@${leg.departurePlanned}`).join("+"),
            legs: legs,
            lines: rides.map(leg => ({ line: leg.line, mode: leg.mode })),
            departure: first?.departure ?? null,
            departurePlanned: first?.departurePlanned ?? null,
            delay: first?.departureDelay ?? null,
            platform: first?.fromPlatform ?? "",
            platformChanged: first?.fromPlatformChanged ?? false,
            arrival: last?.arrival ?? null,
            arrivalDelay: last?.arrivalDelay ?? null,
            interchanges: journey.interchanges ?? Math.max(0, rides.length - 1),
            cancelled: legs.some(leg => leg.cancelled),
            notices: allNotices,
        };
    }).filter(trip => trip.departure !== null);
}

// KVV line colours (from KVV's network map, via Wikipedia's Karlsruhe line modules); others by mode
const LINE_COLORS = {
    "1": ["#ED1C24", "#FFFFFF"], "2": ["#0071BC", "#FFFFFF"], "3": ["#947139", "#FFFFFF"],
    "4": ["#F4C204", "#141414"], "5": ["#00C0F3", "#141414"],
    "S1": ["#00A76D", "#FFFFFF"], "S11": ["#00A76D", "#FFFFFF"], "S12": ["#00A76D", "#FFFFFF"],
    "S2": ["#0071BC", "#FFFFFF"], "S4": ["#9F184C", "#FFFFFF"], "S5": ["#F8B0AC", "#141414"],
    "S51": ["#F69897", "#141414"], "S52": ["#F69897", "#141414"], "S6": ["#282268", "#FFFFFF"],
    "S7": ["#FFF200", "#141414"], "S71": ["#FFF200", "#141414"], "S8": ["#6E692A", "#FFFFFF"],
    "S81": ["#6E692A", "#FFFFFF"], "S9": ["#A6CE42", "#141414"], "S31": ["#00A99D", "#FFFFFF"],
    "S32": ["#00A99D", "#FFFFFF"], "S41": ["#BED730", "#141414"], "S42": ["#0090AD", "#FFFFFF"],
};
const MODE_COLORS = {
    tram: ["#6B6B6B", "#FFFFFF"], sbahn: ["#3D8F5F", "#FFFFFF"], train: ["#6D6E71", "#FFFFFF"],
    bus: ["#7A2E8E", "#FFFFFF"], walk: ["#00000000", "#808080"],
};

function lineColor(line, lineMode) {
    const colors = LINE_COLORS[line] ?? MODE_COLORS[lineMode] ?? MODE_COLORS.train;
    return { background: colors[0], text: colors[1] };
}

// "now", "4 min", "14:56" (more than an hour away)
function until(target, now) {
    const minutes = Math.floor((target - now) / 60000);
    if (minutes <= 0)
        return "now";
    if (minutes < 60)
        return `${minutes} min`;
    return clock(target);
}

function clock(value) {
    const date = new Date(value);
    return `${String(date.getHours()).padStart(2, "0")}:${String(date.getMinutes()).padStart(2, "0")}`;
}

// Trips that can still be reached when it takes `walk` minutes to get to the stop
function reachable(trips, now, walk) {
    return trips.filter(trip => !trip.cancelled || trip.departure > now).filter(trip => trip.departure - (walk || 0) * 60000 >= now - 30000);
}

function routeKey(fromId, toId) {
    return `route:${fromId}>${toId}`;
}

function stationKey(id) {
    return `station:${id}`;
}
