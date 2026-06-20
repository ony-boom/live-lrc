// State — persisted, live-adjusted UI overrides (zoom, alignment, window
// geometry). Written BY the widget when you interact with it, and reloaded on
// next launch so your tweaks stick.
//
// Deliberately separate from Config (config.json):
//   * Config is hand-edited and may contain comments — the widget never writes
//     it, so those are preserved.
//   * State is machine-written via writeAdapter(); round-tripping JSON here is
//     fine because nothing hand-authored lives in it.
//
// Each value is a sentinel-defaulted OVERRIDE: the empty/zero/-1 default means
// "inherit from Config"; any other value wins. Effective values are resolved in
// LyricsWindow.
//
// Path: $XDG_STATE_HOME/live-lrc/state.json (default ~/.local/state/...).
pragma Singleton
import Quickshell
import Quickshell.Io

Singleton {
    id: state

    // Emitted once the state file has been read from disk, so consumers can
    // apply persisted values (a binding onto the JsonAdapter values doesn't
    // reliably react to the async load).
    signal loadedFromDisk()

    readonly property string dir: {
        const xs = Quickshell.env("XDG_STATE_HOME");
        const home = Quickshell.env("HOME") || ".";
        const base = (xs && xs.length) ? xs : (home + "/.local/state");
        return base + "/live-lrc";
    }
    readonly property string path: dir + "/state.json"

    property alias zoom: adapter.zoom
    property alias align: adapter.align
    property alias winW: adapter.winW
    property alias winH: adapter.winH
    property alias winX: adapter.winX
    property alias winY: adapter.winY

    // writeAdapter()'s atomic write needs `dir` to exist; FileView won't create
    // it. The directory is created at startup by LyricsWindow (via the proven
    // Process.exec path — a Singleton has no Component attached object, so it
    // can't run a Process reliably itself). Writes only happen on user
    // interaction, well after that mkdir completes, so the file always lands in
    // an existing directory.
    FileView {
        id: file
        path: state.path
        // No watchChanges: this file is machine-written. Self-reloading after
        // our own writeAdapter() is needless churn and can race the value we
        // just set. (Deleting state.json still resets on next launch.)
        // Persist whenever the widget mutates a value.
        onAdapterUpdated: writeAdapter()
        // Tell consumers the persisted values are now available to apply.
        onLoaded: state.loadedFromDisk()
        // Missing file on first run is expected — don't spam the log.
        printErrors: false

        JsonAdapter {
            id: adapter
            property real zoom: 1.0        // lyric/text font multiplier
            property string align: ""      // "" inherit | left | center | right
            property int winW: 0           // 0  inherit card width
            property int winH: 0           // 0  inherit card height
            property int winX: -1          // -1 inherit card x
            property int winY: -1          // -1 inherit card y
        }
    }
}
