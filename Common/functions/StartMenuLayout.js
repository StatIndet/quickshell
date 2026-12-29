.pragma library

// Slots are independent of screen pixels. Overflow always extends to the right.
const rows = 8;
const liveKinds = ["weather", "calendar", "media"];
const sizes = ["small", "medium", "wide", "large"];

function columns(tile) {
    return tile.size === "small" ? 1 : tile.size === "medium" ? 2 : 4;
}

function height(tile) {
    return tile.size === "small" ? 1 : tile.size === "large" ? 4 : 2;
}

function width(group) {
    return group.tiles.reduce((n, t) => Math.max(n, t.x + columns(t)), 6);
}

function key(tile) {
    return tile.kind === "app" ? "app:" + tile.desktopId : tile.kind;
}

function overlaps(a, b) {
    return a.x < b.x + columns(b) && b.x < a.x + columns(a)
        && a.y < b.y + height(b) && b.y < a.y + height(a);
}

function decode(text) {
    try {
        const data = JSON.parse(text);
        if (data.schemaVersion !== 1 || !Array.isArray(data.groups))
            return null;
        const ids = new Set();
        const keys = new Set();
        for (const group of data.groups) {
            if (typeof group.id !== "string" || !group.id || ids.has(group.id)
                || typeof group.name !== "string" || !Array.isArray(group.tiles))
                return null;
            ids.add(group.id);
            const placed = [];
            for (const t of group.tiles) {
                if (!sizes.includes(t.size) || !Number.isInteger(t.x) || t.x < 0 || t.x > 10000
                    || !Number.isInteger(t.y) || t.y < 0 || t.y + height(t) > rows
                    || keys.has(key(t)) || placed.some(p => overlaps(p, t)))
                    return null;
                if (t.kind === "app") {
                    if (typeof t.desktopId !== "string" || !t.desktopId.trim())
                        return null;
                } else if (!liveKinds.includes(t.kind) || (t.live !== undefined && typeof t.live !== "boolean")) {
                    return null;
                }
                keys.add(key(t));
                placed.push(t);
            }
        }
        return data.groups;
    } catch (_) {
        return null;
    }
}

function initial(pins, resolve) {
    const apps = [];
    for (const pin of pins) {
        if (pin.kind !== "app") continue;
        const app = resolve(pin.desktopId);
        if (!app || app.dragOnly || apps.some(t => t.desktopId === app.id)) continue;
        const index = apps.length;
        apps.push({kind: "app", desktopId: app.id, x: (index % 3) * 2,
                   y: Math.floor(index / 3) * 2, size: "medium"});
        if (apps.length === 6) break;
    }
    const groups = [];
    if (apps.length) groups.push({id: "favorites", name: "", tiles: apps});
    groups.push({id: "live", name: "", tiles: [
        {kind: "weather", size: "wide", x: 0, y: 0},
        {kind: "calendar", size: "medium", x: 4, y: 0},
        {kind: "media", size: "wide", x: 0, y: 2}
    ]});
    return groups;
}

function remove(groups, tile) {
    return groups.map(g => Object.assign({}, g, {tiles: g.tiles.filter(t => key(t) !== key(tile))}));
}

// Freeze unaffected tiles. Find a nearest free rectangle for each displaced
// tile in stable order, preferring existing columns before growing the group.
function place(groups, groupId, tile, x, y) {
    const next = remove(groups, tile);
    const target = next.find(g => g.id === groupId);
    if (!target) return groups;
    const moved = Object.assign({}, tile, {
        x: Math.max(0, Math.round(x)),
        y: Math.max(0, Math.min(rows - height(tile), Math.round(y)))
    });
    const displaced = target.tiles.filter(t => overlaps(t, moved));
    const placed = target.tiles.filter(t => !overlaps(t, moved));
    placed.push(moved);
    let limit = Math.max(width(target), moved.x + columns(moved));
    for (const t of displaced) {
        let best = null;
        let distance = Infinity;
        for (let col = 0; col <= limit; ++col) {
            if (best && col + columns(t) > limit) break;
            for (let row = 0; row <= rows - height(t); ++row) {
                const d = Math.abs(t.x - col) + Math.abs(t.y - row);
                if (d >= distance) continue;
                const candidate = Object.assign({}, t, {x: col, y: row});
                if (placed.some(p => overlaps(p, candidate))) continue;
                best = candidate;
                distance = d;
            }
        }
        placed.push(best);
        limit = Math.max(limit, best.x + columns(best));
    }
    target.tiles = placed;
    return next;
}
