# live-lrc

A floating, frameless **time-synced lyrics** widget for
[Quickshell](https://quickshell.org) — like Musixmatch's mobile overlay. It
follows whatever's playing over **MPRIS**, fetches synced `.lrc` lyrics
(**LRCLIB → NetEase → Musixmatch**), caches them, and highlights/scrolls the
current line. Falls back to plain lyrics, or a clear "No lyrics found".

Built against **Quickshell v0.3.0**.

## How it works

QML (`shell.qml` + `qml/`) is the UI; a one-shot stdlib-only Python script
(`live_lrc/`) fetches lyrics and prints JSON. No daemon, no socket.

## Requirements

- Quickshell **v0.3.0** (`qs`)
- Python **3.9+** (stdlib only)
- An MPRIS player (Spotify, mpv, browsers, `playerctl`, …)

## Run

```sh
qs -p ./shell.qml          # any distro

nix develop && qs -p ./shell.qml   # or, on Nix
nix run .                          # packaged launcher
```

Override backend location if needed: `LIVE_LRC_PYTHON`, `LIVE_LRC_ROOT`.

## Configure

Optional `~/.config/live-lrc/config.json` (every key has a default; edits apply
live). Copy the sample to start:

```sh
mkdir -p ~/.config/live-lrc && cp config.example.json ~/.config/live-lrc/config.json
```

- **`theme`** — colors, `fontSize`, `textAlign`, `cornerRadius`, `cardBorder`, …
- **`window.mode`** — `"window"` (default, a normal WM window) or `"overlay"`
  (frameless floating widget); plus `width`/`height`/`x`/`y` and `layer`.
- **`behavior`** — `scrollDurationMs`, `positionPollMs`, `showInterludes`.
- **`sources`** — `cache`, `musixmatch` on/off.

**Live controls** (persist in `$XDG_STATE_HOME/live-lrc/state.json`):
`Ctrl`+scroll or **A−/A+** to zoom, **L/C/R** to align. In overlay mode, drag the
header to move and the bottom-right corner to resize; in window mode the WM does
that.

## Backend by hand

```sh
python3 -m live_lrc.fetch --title "Bohemian Rhapsody" --artist "Queen" --duration 354
```

Prints `{ found, synced, source, lrc, plain, … }`. Flags: `--duration`,
`--no-cache`, `--enable-musixmatch`.

## License

MIT
