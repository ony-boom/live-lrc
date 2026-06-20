# live-lrc

A floating, frameless desktop widget for [Quickshell](https://quickshell.org)
that shows **time-synced lyrics** for whatever song is currently playing — like
Musixmatch's mobile lyrics overlay. The current line is highlighted and the view
auto-scrolls in sync with playback.

- Detects the playing track over **MPRIS** (handled natively by Quickshell).
- Fetches synced `.lrc` lyrics, trying **LRCLIB → NetEase → Musixmatch**.
- Caches results locally so the same song isn't re-queried.
- Falls back gracefully: plain (unsynced) lyrics if that's all there is, or a
  clear "No lyrics found" message.

## Architecture

Two pieces, kept deliberately simple:

| Piece | Language | Job |
|-------|----------|-----|
| `shell.qml` + `qml/` | QML (Quickshell) | The floating UI: MPRIS, position sync, highlight/scroll, drag. |
| `live_lrc/` | Python (stdlib only) | One-shot lyric fetcher invoked per song change; prints JSON. |

QML runs the Python backend via Quickshell's `Process` on each song change and
parses the JSON it prints to stdout. There is **no daemon and no socket** — the
backend is a plain script you can also run by hand (see below).

Built and verified against **Quickshell v0.3.0**.

## Requirements

- Quickshell **v0.3.0** (the `qs` CLI)
- Python **3.9+** (standard library only — no `pip install` needed)
- A running MPRIS-capable media player (Spotify, mpv, browsers, `playerctl`, …)

## Running

### Any distro (Arch / Fedora / Debian / …)

Install Quickshell via your package manager, then from the repo root:

```sh
qs -p ./shell.qml
```

The widget locates the backend via `live_lrc/` next to `shell.qml`. To point at
a specific interpreter or a different backend location, set:

```sh
export LIVE_LRC_PYTHON=/usr/bin/python3   # default: python3 on PATH
export LIVE_LRC_ROOT=/path/to/live-lrc    # default: working directory
```

### NixOS / Nix (one packaging option, not the only one)

```sh
nix develop          # dev shell: pinned quickshell + python3 + playerctl
qs -p ./shell.qml

# or run the packaged launcher (wraps everything):
nix run .            # -> the `live-lrc` binary
```

## Configuration

All settings live in **`~/.config/live-lrc/config.json`** (JSON, chosen because
both Quickshell and Python read it with no extra dependencies). The file is
**optional** — every key has a default, so you only specify what you want to
change. Edits **apply live**; no restart needed.

```sh
mkdir -p ~/.config/live-lrc
cp config.example.json ~/.config/live-lrc/config.json
```

Sections (see `config.example.json` for the full set with defaults):

- **`theme`** *(theming — the main customization surface)*: `background`,
  `cornerRadius`, `cardBorder` (hairline edge around the card, off by default),
  `fontFamily`, `fontSize`, `textAlign` (`left`/`center`/`right`, default `left`),
  `currentScale` (how much the active line grows), and per-state line colors
  `currentColor` / `upcomingColor` / `pastColor`, plus `titleColor` /
  `artistColor` / `statusColor`. Colors are `"#RRGGBB"` or `"#AARRGGBB"`
  (alpha first).
- **`window`**: `width`, `height`, initial `x`/`y`, `mode`, and `layer`.
  - `mode`: `"overlay"` (default) = a frameless floating widget that sits above
    the desktop (drag/resize it yourself); `"window"` = a **normal window** your
    window manager decorates and manages (title bar, move/resize/minimize,
    appears in the taskbar and alt-tab).
  - `layer` *(overlay mode only)*: `"top"` = above normal windows,
    `"overlay"` = above fullscreen too, `"bottom"` = behind everything.
- **`behavior`**: `positionPollMs` (sync granularity), `scrollDurationMs`
  (line-glide speed), `showInterludes` (♪ for instrumental gaps), `draggable`.
- **`sources`**: `cache` on/off, `musixmatch` on/off (unofficial last resort).
  These are also honored by the standalone backend below.

### Live controls

You can also adjust things directly on the widget — these persist across
restarts in `$XDG_STATE_HOME/live-lrc/state.json` (default
`~/.local/state/live-lrc/state.json`), kept separate from your hand-edited
`config.json`:

- **Zoom**: `Ctrl`+scroll over the lyrics, or the **A−/A+** buttons in the
  floating toolbar (bottom-center by default).
- **Text alignment**: the **L/C/R** button in the toolbar cycles
  left → center → right (the letter shows the current alignment).
- **Move the toolbar**: drag the **⠿** grip on the toolbar to reposition it
  anywhere on the card.
- **Toolbar orientation**: the **⇄/⇅** button toggles the toolbar between a
  horizontal row and a vertical column.
- **Resize**: drag the **bottom-right corner** (no visible marker; it highlights on hover).
- **Move**: drag the header (as before).

(In `"window"` mode, moving and resizing are done through your window manager's
normal window controls instead; zoom and alignment still work as above.)

To reset any of these back to your config defaults, delete `state.json` (or the
relevant key in it).

## Backend by hand

The fetcher is a normal Python module — handy for debugging a missing/mismatched
lyric without launching the widget:

```sh
python3 -m live_lrc.fetch --title "Bohemian Rhapsody" --artist "Queen" --duration 354
```

It prints a single JSON object: `{ found, synced, source, lrc, plain, ... }`.
Useful flags:

- `--duration <seconds>` — improves LRCLIB match accuracy
- `--no-cache` — bypass the on-disk cache
- `--enable-musixmatch` — allow the unofficial last-resort source (off by default)

Cache lives under `$XDG_CACHE_HOME/live-lrc/` (default `~/.cache/live-lrc/`).

## Lyric sources

1. **LRCLIB** (`lrclib.net`) — primary, no API key, exact match by duration.
2. **NetEase Cloud Music** — unofficial fallback.
3. **Musixmatch** — unofficial last resort; needs a session token and is
   **disabled** unless you pass `--enable-musixmatch` (see `live_lrc/sources/musixmatch.py`).

## License

MIT
