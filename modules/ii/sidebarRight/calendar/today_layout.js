.pragma library

// Calendar.eventsForDate supplies appointments in start order, including overlaps.
// The timeline stops right after the last appointment of the day instead of stretching to midnight.
function layout(startMinute, events, minHourHeight, minCardHeight) {
    const gaps = [];
    let fixedHeight = 0;
    let busyUntil = startMinute;
    let lastStart = null;

    function checkGap(end) {
        const duration = end - busyUntil;
        if (duration <= 4 * 60)
            return;

        // The latest card can extend beyond its end time at the smallest scale.
        const clearance = lastStart === null ? 0
            : Math.max(0, minCardHeight + 2 - (busyUntil - lastStart) * minHourHeight / 60);
        const height = 24;
        gaps.push({ start: busyUntil, end, clearance, height });
        fixedHeight += clearance + height;
    }

    for (const event of events) {
        checkGap(event.displayStartMin);
        busyUntil = Math.max(busyUntil, event.displayEndMin);
        lastStart = Math.max(startMinute, event.displayStartMin);
    }

    const endMinute = events.length ? Math.min(1440, busyUntil) : startMinute;
    let minutes = Math.max(0, endMinute - startMinute);
    for (const gap of gaps)
        minutes -= (gap.end - gap.start);

    // Ensure the last card has enough room if its minimum height exceeds its scaled duration.
    if (events.length && lastStart !== null)
        fixedHeight += Math.max(0, minCardHeight + 2 - (endMinute - lastStart) * minHourHeight / 60);

    return { startMinute, endMinute, gaps, fixedHeight, hours: minutes / 60 };
}

function offsetFor(layout, minute, hourHeight) {
    let offset = (minute - layout.startMinute) * hourHeight / 60;
    for (const gap of layout.gaps) {
        if (minute <= gap.start)
            break;
        const duration = gap.end - gap.start;
        const fraction = Math.min(1, (minute - gap.start) / duration);
        offset += fraction * (gap.height + gap.clearance - duration * hourHeight / 60);
    }
    return offset;
}
