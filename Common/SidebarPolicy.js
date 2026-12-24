.pragma library

function normalizeSide(value, fallback) {
    return value === "left" || value === "right" ? value : fallback;
}

function normalizeTarget(value) {
    const target = String(value || "").trim().toLowerCase();
    // Compatibility aliases identify content, regardless of its configured edge.
    if (target === "dashboard" || target === "left")
        return "dashboard";
    if (target === "quicksettings" || target === "right")
        return "quicksettings";
    return target === "weather" ? "weather" : "";
}

function targetView(target) {
    const role = normalizeTarget(target);
    if (role === "dashboard")
        return "info";
    return role === "quicksettings" ? "settings" : role;
}

function targetOpen(target, open, view) {
    const requested = targetView(target);
    return requested ? open && requested === view : null;
}

function edgeOpen(side, open, configuredSide) {
    return open && side === configuredSide;
}
