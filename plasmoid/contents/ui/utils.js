.pragma library

/*
 * Pure helpers shared by the compact and full views. Kept free of QML types
 * so both can use them without either owning the other.
 */

/**
 * Rank a tier by name. Tiers arrive sorted hottest-threshold-first, so
 * index 0 is the most severe and gets the highest rank. 0 means "normal".
 */
function severityOf(tiers, name) {
    if (!name || !tiers) {
        return 0;
    }
    for (var i = 0; i < tiers.length; ++i) {
        if (tiers[i].name === name) {
            return tiers.length - i;
        }
    }
    return 0;
}

/** Rank the tier a bare temperature falls into. */
function severityOfTemp(tiers, temp) {
    if (!tiers) {
        return 0;
    }
    for (var i = 0; i < tiers.length; ++i) {
        if (temp >= tiers[i].threshold) {
            return tiers.length - i;
        }
    }
    return 0;
}

/**
 * Pick the status icon for a severity rank. Breeze's warning and error icons
 * already carry the right colour, which beats masking a non-symbolic icon
 * into a solid block.
 */
function statusIcon(level, maxLevel) {
    if (level <= 0) {
        return "temperature-warm";
    }
    return level >= maxLevel ? "dialog-error" : "dialog-warning";
}

function pad(value) {
    return value < 10 ? "0" + value : "" + value;
}

function formatDuration(seconds) {
    var total = Math.max(0, Math.round(seconds));
    if (total < 60) {
        return total + "s";
    }
    var minutes = Math.floor(total / 60);
    if (minutes < 60) {
        return minutes + "m " + pad(total % 60) + "s";
    }
    return Math.floor(minutes / 60) + "h " + pad(minutes % 60) + "m";
}
