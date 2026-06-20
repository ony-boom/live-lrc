// LRC parser — turns raw [mm:ss.xx] lyric text into a sorted line list.
//
// Handles:
//   - multiple timestamps on one line:  [00:12.30][01:05.00] chorus
//   - 2- or 3-digit fractional seconds:  [00:12.3] / [00:12.34] / [00:12.345]
//   - metadata tags ([ar:], [ti:], [length:] ...) which are skipped
//   - blank timed lines (kept, as interludes) and untimed junk (dropped)
//
// Returns: [{ timeMs: Number, text: String }, ...] sorted ascending by time.
.pragma library

// Matches a single [mm:ss.xx] (or [mm:ss]) timestamp; fraction optional.
var TS = /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/g;

function fractionToMs(frac) {
    if (!frac) return 0;
    // Normalize "3" -> 300ms, "34" -> 340ms, "345" -> 345ms.
    if (frac.length === 1) return parseInt(frac, 10) * 100;
    if (frac.length === 2) return parseInt(frac, 10) * 10;
    return parseInt(frac.slice(0, 3), 10);
}

function parse(lrc) {
    var out = [];
    if (!lrc) return out;

    var lines = lrc.split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        TS.lastIndex = 0;

        // Collect every timestamp on this line, then the trailing text.
        var stamps = [];
        var m;
        var lastEnd = 0;
        while ((m = TS.exec(line)) !== null) {
            var min = parseInt(m[1], 10);
            var sec = parseInt(m[2], 10);
            stamps.push(min * 60000 + sec * 1000 + fractionToMs(m[3]));
            lastEnd = TS.lastIndex;
        }
        if (stamps.length === 0) continue; // metadata tag or untimed line

        var text = line.slice(lastEnd).trim();
        for (var s = 0; s < stamps.length; s++) {
            out.push({ timeMs: stamps[s], text: text });
        }
    }

    out.sort(function (a, b) { return a.timeMs - b.timeMs; });
    return out;
}

// Binary search: index of the last line whose timeMs <= positionMs, or -1
// when playback is before the first line. `lines` must be sorted by parse().
function activeIndex(lines, positionMs) {
    var lo = 0, hi = lines.length - 1, ans = -1;
    while (lo <= hi) {
        var mid = (lo + hi) >> 1;
        if (lines[mid].timeMs <= positionMs) {
            ans = mid;
            lo = mid + 1;
        } else {
            hi = mid - 1;
        }
    }
    return ans;
}
