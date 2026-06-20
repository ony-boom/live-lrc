// Fetcher — runs the one-shot Python backend and exposes its parsed result.
//
// Call fetch(title, artist, album, duration). When the process finishes, the
// stdout JSON is parsed and `result` is updated, then `resolved` fires. Only
// the latest request matters: a new fetch() supersedes any in-flight one.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    // Latest parsed payload from live_lrc.fetch (see fetch.py for shape), e.g.
    // { found, synced, source, lrc, plain, title, artist, album }. Null until
    // the first result arrives.
    property var result: null
    property bool loading: false

    // Backend toggles (wired from Config). On-disk cache and the unofficial
    // Musixmatch last-resort source.
    property bool useCache: true
    property bool enableMusixmatch: false

    signal resolved(var payload)

    // Resolved once from the environment the launcher/devShell sets up.
    readonly property string pythonBin: (Quickshell.env("LIVE_LRC_PYTHON") || "python3")
    readonly property string root: (Quickshell.env("LIVE_LRC_ROOT") || Quickshell.workingDirectory || ".")

    // forceFresh bypasses the on-disk cache for this one request (used by the
    // manual retry, so a cached "not found" doesn't just come straight back).
    function fetch(title, artist, album, duration, forceFresh) {
        if (!title) return;
        // Guard against re-fetching the same request the Process is already on.
        const args = [pythonBin, "-m", "live_lrc.fetch", "--title", title];
        if (artist) { args.push("--artist", artist); }
        if (album) { args.push("--album", album); }
        if (duration && duration > 0) { args.push("--duration", String(Math.round(duration))); }
        if (!useCache || forceFresh) { args.push("--no-cache"); }
        if (enableMusixmatch) { args.push("--enable-musixmatch"); }

        loading = true;
        proc.exec({
            command: args,
            workingDirectory: root,
            // Make the live_lrc package importable without installing it.
            environment: { "PYTHONPATH": root },
            clearEnvironment: false
        });
    }

    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                let payload = null;
                try {
                    payload = JSON.parse(this.text);
                } catch (e) {
                    payload = { found: false, synced: false, source: null,
                                lrc: null, plain: null, error: "parse" };
                }
                root.result = payload;
                root.resolved(payload);
            }
        }
    }
}
