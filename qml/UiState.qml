// UiState — persisted, live-adjusted UI overrides (zoom, alignment, window
// geometry). Written BY the widget when you interact with it, and reloaded on
// next launch so your tweaks stick.
//
// NOTE: this singleton must NOT be named "State" — that collides with QtQuick's
// built-in `State` type, which wins name resolution, so every `State.*` access
// silently hit the wrong type and nothing ever persisted. Hence "UiState".
//
// Deliberately separate from Config (config.json):
//   * Config is hand-edited and may contain comments — the widget never writes
//     it, so those are preserved.
//   * UiState is machine-written via writeAdapter(); round-tripping JSON here is
//     fine because nothing hand-authored lives in it.
//
// Each value is a sentinel-defaulted OVERRIDE: the empty/zero/-1 default means
// "inherit from Config"; any other value wins. Effective values are resolved in
// LyricsContent (zoom/align) and LyricsWindow (geometry).
//
// Path: $XDG_STATE_HOME/live-lrc/state.json (default ~/.local/state/...).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: uiState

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
    property alias tbX: adapter.tbX
    property alias tbY: adapter.tbY
    property alias tbOrient: adapter.tbOrient

    // writeAdapter()'s atomic write needs `dir` to exist; FileView won't create
    // it. The directory is created at startup by LyricsContent (via the proven
    // Process.exec path — a Singleton has no Component attached object, so it
    // can't run a Process reliably itself). Writes only happen on user
    // interaction, well after that mkdir completes, so the file always lands in
    // an existing directory.
    FileView {
        id: file
        path: uiState.path
        // No watchChanges: this file is machine-written. Self-reloading after
        // our own writeAdapter() is needless churn and can race the value we
        // just set. (Deleting state.json still resets on next launch.)
        // Persist whenever the widget mutates a value — but DEBOUNCED: when
        // several properties change in one tick (e.g. tbX + tbY + tbOrient),
        // firing writeAdapter() per change races and drops some values. The
        // timer coalesces them into a single write after the tick settles.
        onAdapterUpdated: saveTimer.restart()
        // Tell consumers the persisted values are now available to apply.
        onLoaded: uiState.loadedFromDisk()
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
            property int tbX: -1           // -1 toolbar default pos (bottom-center)
            property int tbY: -1           // -1 toolbar default pos
            property string tbOrient: ""   // "" inherit | horizontal | vertical
        }
    }

    // Coalesces a burst of property writes into one writeAdapter() (see above).
    Timer {
        id: saveTimer
        interval: 60
        onTriggered: file.writeAdapter()
    }
}
