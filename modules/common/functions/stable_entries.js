.pragma library

// Workaround for a ScriptModel bug in Quickshell 0.3.2, to be removed with 0.3.3 (see README.md).
//
// When a row matched only by objectProp or by its fields, not as the same object, ScriptModel
// overwrote it and every following row in place, so delegates kept their type and state but got
// another entry's data. Same objects are matched correctly, so this returns the entries with each
// one replaced by the object returned last time for an entry with the same content.
// cache: an object kept by the caller (one per list); entries: the new entries, each unique.
function reuse(cache, entries) {
    const previous = cache.entries ?? new Map();
    const next = new Map();
    const result = Array.from(entries, entry => {
        const key = JSON.stringify(entry);
        const kept = next.has(key) ? entry : (previous.get(key) ?? entry);
        next.set(key, kept);
        return kept;
    });
    cache.entries = next;
    return result;
}
