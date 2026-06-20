// Config — live-reloading JSON configuration singleton.
//
// Reads $XDG_CONFIG_HOME/live-lrc/config.json (default ~/.config/live-lrc/
// config.json). The file is OPTIONAL: every property below has a default, so a
// missing or partial config just uses defaults. Edits on disk reload live
// (watchChanges) — no restart needed. Config is read-only here (the widget
// never writes it back), so the file stays entirely user-owned.
//
// Access from anywhere as e.g. Config.theme.background, Config.window.width.
pragma Singleton
import Quickshell
import Quickshell.Io

Singleton {
    id: config

    readonly property string path: {
        const xdg = Quickshell.env("XDG_CONFIG_HOME");
        const home = Quickshell.env("HOME") || ".";
        const base = (xdg && xdg.length) ? xdg : (home + "/.config");
        return base + "/live-lrc/config.json";
    }

    // Section accessors (see defaults in the JsonAdapter below).
    readonly property JsonObject theme: adapter.theme
    readonly property JsonObject window: adapter.window
    readonly property JsonObject behavior: adapter.behavior
    readonly property JsonObject sources: adapter.sources

    FileView {
        id: file
        path: config.path
        watchChanges: true
        onFileChanged: reload()
        // No onAdapterUpdated/writeAdapter: config flows one way, disk -> widget.

        JsonAdapter {
            id: adapter

            // Colors accept "#RRGGBB" or "#AARRGGBB" (alpha first).
            property JsonObject theme: JsonObject {
                property string background: "#e6101014"  // card fill (with alpha)
                property int cornerRadius: 16
                property bool cardBorder: false          // hairline edge around the card
                property string fontFamily: ""           // "" = system default
                property int fontSize: 18                // lyric line size
                property string textAlign: "left"        // left | center | right
                property real currentScale: 1.22         // current-line emphasis
                property string currentColor: "#ffffff"  // active line
                property string upcomingColor: "#8cffffff" // not-yet-sung lines
                property string pastColor: "#52ffffff"   // already-sung lines
                property int titleFontSize: 16
                property string titleColor: "#ffffff"
                property string artistColor: "#bbffffff"
                property string statusColor: "#99ffffff" // "Searching…" etc.
            }

            property JsonObject window: JsonObject {
                property int width: 560                   // landscape by default
                property int height: 360
                property int x: 48                       // initial top-left x
                property int y: 48                       // initial top-left y
                // "overlay" = frameless floating layer-shell widget (default);
                // "window" = a normal toplevel window the WM decorates/manages.
                property string mode: "overlay"
                property string layer: "top"             // top | overlay | bottom (overlay mode only)
            }

            property JsonObject behavior: JsonObject {
                property int positionPollMs: 200         // sync granularity
                property int scrollDurationMs: 400       // line-glide duration
                property bool showInterludes: true       // show ♪ for blank lines
                property bool draggable: true
            }

            // Mirrors the Python backend's knobs; the widget passes these to it.
            property JsonObject sources: JsonObject {
                property bool cache: true
                property bool musixmatch: false          // unofficial last resort
            }
        }
    }
}
