.pragma library

// Jump to a day by typing G and then its month and day: MMDD, or MDD for the months 2-9
// (a leading 0 or 1 means a two-digit month: 01-12). The year is the one that puts the month
// between two months before and nine months after the current month.
// G, one or two digits and Enter/Space: the next day with that day of month.

// The window is always twelve months: a month that is not among the last MONTHS_BACK
// lies ahead, so the months ahead follow from it.
const MONTHS_BACK = 2;
const MONTHS_AHEAD = 12 - 1 - MONTHS_BACK;

// Digits a complete entry has, once its first digit is known
function totalDigits(digits) {
    if (digits.length === 0)
        return 4;
    return digits[0] === "0" || digits[0] === "1" ? 4 : 3;
}

// Year for a month (1-12) relative to today. In December: October to December are this year's,
// January to September next year's.
function yearFor(month, today) {
    let diff = (month - 1) - today.getMonth();
    let year = today.getFullYear();
    if (diff < -MONTHS_BACK)
        year += 1;
    else if (diff > MONTHS_AHEAD)
        year -= 1;
    return year;
}

// { complete, date }: date is null for an incomplete entry or one that is no real day
function parse(digits, today) {
    if (!/^[0-9]*$/.test(digits) || digits.length < totalDigits(digits))
        return { complete: false, date: null };
    const monthDigits = totalDigits(digits) - 2;
    const month = parseInt(digits.slice(0, monthDigits), 10);
    const day = parseInt(digits.slice(monthDigits), 10);
    if (month < 1 || month > 12 || day < 1)
        return { complete: true, date: null };
    const year = yearFor(month, today);
    const date = new Date(year, month - 1, day);
    if (date.getMonth() !== month - 1) // e.g. 0231
        return { complete: true, date: null };
    return { complete: true, date: date };
}

// Enter or Space after one or two digits: the next day with that day of month, today included
// (24 on Dec 15 is Dec 24, 10 is Jan 10; months without a 31st are skipped). Null if there is none.
function nextDayOfMonth(digits, today) {
    if (!/^[0-9]{1,2}$/.test(digits))
        return null;
    const day = parseInt(digits, 10);
    if (day < 1 || day > 31)
        return null;
    for (let offset = 0; offset < 13; offset++) {
        const date = new Date(today.getFullYear(), today.getMonth() + offset, day);
        if (date.getDate() !== day)
            continue; // This month has no such day
        if (offset > 0 || day >= today.getDate())
            return date;
    }
    return null;
}

// One field per digit: the typed digit, or the letter of what belongs there (M or D)
// as a grey placeholder. "1" -> 1 M D D; "3" -> 3 D D.
function fields(digits) {
    const layout = totalDigits(digits) === 4 ? "MMDD" : "MDD";
    return layout.split("").map((placeholder, i) => ({ digit: digits[i] ?? "", placeholder: placeholder }));
}
