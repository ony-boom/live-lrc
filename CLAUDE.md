# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this project is

A floating, frameless desktop widget for **Quickshell** that displays time-synced lyrics for the currently-playing song — like Musixmatch's mobile lyrics overlay. It detects the active track over MPRIS, fetches synced LRC lyrics, and scrolls/highlights them in sync with playback position. Built and verified against **Quickshell v0.3.0**.

## Commands

```sh
# Run the widget (needs the qs CLI + a Wayland session + an MPRIS player)
qs -p ./shell.qml                 # or: nix develop, then the same
nix run .                         # packaged launcher (wraps qs + python)

# Backend by hand — the fetcher is a normal stdlib-only Python module
python3 -m live_lrc.fetch --title "Bohemian Rhapsody" --artist "Queen" --duration 354
#   flags: --no-cache  --enable-musixmatch  --album "..."

# Lint a QtQuick-only QML file (Quickshell-importing files need a full QS build)
qmllint -I "$(dirname $(which qmllint))/../lib/qt-6/qml" qml/Lyrics.qml
```

There is no test suite. The backend is verified by running it directly (network +
cache + not-found paths); the LRC parser logic in `qml/LrcParser.js` is plain JS
runnable under `node`. Full widget verification requires a real Quickshell+Wayland
environment, which a headless sandbox cannot provide.

## Architecture

Two processes, kept deliberately split so the hard logic stays out of C++:

- **QML/Quickshell widget** (`shell.qml`, `qml/`) — the floating UI. Consumes track metadata and playback position via **Quickshell's built-in MPRIS service** (`Quickshell.Services.Mpris` — do **not** reinvent MPRIS). Renders the LRC, highlights the current line, auto-scrolls, is draggable/positionable.
- **Python backend** (`live_lrc/`) — a **one-shot** stdlib-only lyric fetcher. QML's `Process` runs it on each song change and reads JSON from **stdout**; it exits immediately. No daemon, no socket. Locates the package via `LIVE_LRC_PYTHON` / `LIVE_LRC_ROOT` env vars (set by the launcher/devShell; default `python3` + cwd).

The split exists because the user is not comfortable in C++. Prefer Python for any non-trivial logic; reach for QML only for what the UI layer genuinely needs.

### Key files

- `qml/LyricsContent.qml` — **the widget itself**, window-agnostic: owns player selection, song-change refetch (debounced), the position-sync `Timer`, live zoom/alignment (+ persistence via `UiState`), the UiState-dir `mkdir`, the card visuals (header/body/toolbar) and all fallback states. **Start here** for anything about lyrics/MPRIS/UI behavior. It is a `Rectangle` (the card) that fills its parent and knows nothing about how it's windowed.
- `qml/LyricsWindow.qml` — the **overlay** window wrapper (layer-shell, default). Positions `LyricsContent` as a movable card inside a full-screen transparent surface, adds the clickthrough `mask`, the in-surface drag handle (over the header region, sized via `card.headerHeight`) and resize grip, and persists card **geometry** (`UiState.winX/Y/W/H`) on release.
- `qml/LyricsToplevel.qml` — the **normal-window** wrapper (`FloatingWindow`). The WM decorates/moves/resizes it; `LyricsContent` just fills it with squared corners (`cornerRadius: 0`). No mask/drag/resize of our own. Selected by `Config.window.mode === "window"`.
- `shell.qml` — a `Loader` whose `sourceComponent` picks exactly one wrapper from `Config.window.mode` (`"overlay"` default | `"window"`).
- `qml/Fetcher.qml` — wraps the `Process` that runs `live_lrc.fetch`, parses stdout JSON, emits `resolved`.
- `qml/Lyrics.qml` — the auto-scrolling `ListView`. Current-line emphasis is keyed off **`activeIndex` (the playback line), NOT `currentIndex`**, so scrolling never changes which line is highlighted. **Auto-scroll is self-driven** (`highlightRangeMode: NoHighlightRange`): `scrollToActive()` measures the centered target via `positionViewAtIndex` then animates `contentY` from the current position (`scrollAnim`, `InOutCubic`) — this glides smoothly even after the user scrolled far away, which the built-in highlight-range follow did not. Manual interaction sets `userScrolling` (pauses auto-scroll); a `resumeTimer` (~3.5s after `onMovementEnded`) glides back to the active line. Emphasis is `scale` (no layout reflow). Side padding is `sidePadding` (24px). Because `scale` magnifies past the edges, the line wrap width is pre-divided by `currentScale` and `transformOrigin` is pinned to the aligned edge (left/center/right) so the magnified line always stays fully visible.
- `qml/LrcParser.js` — `parse(lrc)` → sorted `[{timeMs,text}]`; `activeIndex(lines, posMs)` binary-search. Pure, node-testable.
- `live_lrc/fetch.py` — CLI + source driver (tries each source, prefers first synced hit). `live_lrc/sources/*` — one module per source, each `fetch(...)→dict|None`. `live_lrc/cache.py` — `$XDG_CACHE_HOME/live-lrc` JSON cache (negatives have a TTL).
- `qml/Config.qml` — **config singleton**. `pragma Singleton` + `FileView`/`JsonAdapter` reading `~/.config/live-lrc/config.json` with **live reload** and typed defaults; accessed globally as `Config.theme.*` / `Config.window.*` / `Config.behavior.*` / `Config.sources.*` (no import needed — Quickshell auto-registers singletons by filename). `live_lrc/config.py` reads the **same** file (stdlib `json`) so the standalone backend honors `sources.*` too; CLI flags override config.
- `qml/UiState.qml` — **persisted live-UI overrides** singleton (`UiState.zoom/align/winW/winH/winX/winY/tbX/tbY/tbOrient` — the last three are the toolbar's position + horizontal/vertical orientation). **MUST NOT be named `State`** — that collides with QtQuick's built-in `State` type, which wins name resolution, so every `State.*` access silently resolved to the wrong type (`State.dir` → `undefined`, the mkdir got a bad arg, and writes/reads no-op'd → nothing ever persisted). qmllint flags this as `Member ... not found on type "QQuickState"`. Hence `UiState`. Separate from Config because it is machine-written: `FileView` is two-way here (`onAdapterUpdated: writeAdapter()`) to `$XDG_STATE_HOME/live-lrc/state.json`. Config stays read-only so hand-authored comments survive. Each value is a sentinel default (`""`/`0`/`-1`) meaning "inherit from Config". **Persistence wiring (each part was a real bug):** (a) `writeAdapter`'s atomic write needs the dir to exist and `FileView` won't create it. **A Quickshell `Singleton` has no `Component` attached object** (using `Component.onCompleted` in `UiState` is a hard load error), and the declarative `Process { running: true }` inside the Singleton didn't create the dir either — so the mkdir is run from **`LyricsContent.Component.onCompleted` via `Process.exec(["mkdir","-p",UiState.dir])`** (a plain `Item`/`Rectangle` supports `Component.onCompleted`; `exec` is the proven path the Fetcher uses). `LyricsContent` runs in BOTH window modes, so the dir gets created either way. Writes only happen on user interaction, long after that mkdir, so the file always lands in an existing dir. (b) Loading is async and a binding onto `UiState.*` won't pick it up — `UiState` emits `loadedFromDisk()` from `FileView.onLoaded`. Two consumers seed from it (each at `Component.onCompleted` AND on that signal): `LyricsContent.seedZoomAlign()` copies `zoom`/`align` into its LOCAL `zoom`/`alignName` props, and `LyricsWindow.seedGeometry()` copies `winX/Y/W/H` into its LOCAL `cardX/Y/W/H` props (overlay-only — in normal mode the WM owns geometry). All are plain Config/literal defaults, never bound to `UiState`. `LyricsContent` imports `Quickshell.Io` (for `Process`). **(c) The write MUST be debounced** — `onAdapterUpdated: writeAdapter()` (per-change) RACES when several properties change in one tick (e.g. `tbX`+`tbY`+`tbOrient` from one action) and silently drops some values. `UiState` instead does `onAdapterUpdated: saveTimer.restart()` with a 60ms `Timer` that calls `writeAdapter()` once after the burst settles.

### Configuration

Single JSON file `~/.config/live-lrc/config.json` (optional; defaults live in code), read by **both** QML and Python — JSON chosen because it needs no extra deps on either side and QML's `JsonAdapter` live-reloads it. Adding a setting = add a property to the matching `JsonObject` in `qml/Config.qml` (with default) and reference `Config.<section>.<key>` where needed; backend settings additionally go in `live_lrc/config.py`. Sample: `config.example.json`. Theming is the primary surface (`Config.theme.*`). Defaults must stay in the code so a missing/partial file still works.

### Confirmed Quickshell v0.3.0 APIs (from context7 — do not re-guess)

`MprisPlayer`: `trackTitle`, `trackArtist`, `trackAlbum`, `length` (s), `position` (s), `playbackState` (`MprisPlaybackState.Playing/Paused/Stopped`), `uniqueId`. `position` does **not** self-update — a `Timer` calls `player.positionChanged()` to refresh bindings. `Mpris.players` is `ObjectModel<MprisPlayer>` (use `.values`). `Process` + `StdioCollector { onStreamFinished }` for stdout.

**Live controls** (zoom + alignment + the toolbar itself live in `LyricsContent`, so they work in both window modes; the resize grip is overlay-only, in `LyricsWindow`): zoom (Ctrl+wheel + A−/A+ buttons in a **floating toolbar**), alignment cycle button (same toolbar), bottom-right resize grip. **The toolbar is draggable** (the `⠿` grip — drag in card coords via `mapToItem(content,…)`, clamped to the card) **and orientation-switchable** (the `⇄`/`⇅` button toggles row↔column via a `Grid` with `columns: vertical ? 1 : 100`); its position defaults to bottom-center (sentinel `tbX/tbY = -1`) and both position + orientation persist in `UiState`. Controls were moved out of the top-right header corner because corner/top placement proved unreliable for clicks. **Input gotchas (learned the hard way):** (1) the clickthrough mask uses **explicit `Region { x/y/width/height }`** bound to the card, NOT `Region { item: card }` — the `item:` form left part of the card outside the input region, so right-side controls got no clicks while left-side drag worked. No `radius` on the mask either (rounds-off = clips corners). (2) Use a `WheelHandler { acceptedModifiers: Qt.ControlModifier }` for Ctrl+wheel zoom, NOT a `acceptedButtons: NoButton` MouseArea (which doesn't reliably get wheel events); acceptedModifiers lets plain wheel still scroll the lyric list. (3) a `hoverEnabled` MouseArea fires `onPositionChanged` on *hover* (no press), so the resize grip MUST guard `if (!pressed) return` or the card jumps to the cursor on hover. (4) the clickthrough `mask: Region { item: card }` must NOT set a `radius` — a rounded mask clips the clickable area at the corners, exactly where the top-right control buttons live (visual rounding stays on the card Rectangle). (3b) **Don't drive live UI from a `readonly` binding onto a `UiState.*` (singleton JsonAdapter) value** — those bindings don't reliably re-evaluate when the singleton property is written, so the UI won't update. Instead use a LOCAL writable property seeded from `UiState` (`property real zoom: UiState.zoom`), assign it directly on user action (reactive), and write `UiState` separately for persistence — same pattern as `cardX/Y/W/H` (which is why dragging always worked while button-driven zoom/align didn't). `UiState` has no `watchChanges` (machine-written; avoid self-reload races). Drag/resize update volatile `cardX/Y/W/H` live and persist to `UiState` only `onReleased` (never per-move). Zoom/align persist immediately. `cardX/Y/W/H` initialize from `UiState`-or-`Config` and break their binding on first drag; effective `zoom`/`hAlign`/`lyricFontSize` are readonly bindings off `UiState`+`Config`. The resize grip has no permanent indicator (hover-only hint).

**UI/motion conventions** (keep consistent when adding UI): micro-interactions (press/hover) animate **~140ms `Easing.OutCubic`**; small state changes ~220ms; the card entrance is a one-shot fade+scale (<300ms, ease-out). **Shape morphs use a spring, not easing** — the toolbar's horizontal↔vertical switch springs its width/height AND the `Grid` `move` transition with one balanced `SpringAnimation { spring: 4; damping: 0.4; mass: 1; epsilon: 0.5 }` (a flat ease felt mechanical; easing can't settle organically — see userinterface-wiki `physics-spring-for-overshoot`). Same params across the reshape so the pill morphs as one object. Interactive controls give tactile feedback — a `scale: 0.92` on press plus a color step — and their **hit area (MouseArea/Item) is larger than the visible pill** (Fitts; ≥32px). Shadows/edges: no pure black — use neutral dark tints (`#cc191920`) and alpha-white hairline borders (`#1fffffff`) that adapt to any wallpaper. Nested radii are concentric (card 16 → toolbar 12 → pill 8). The "Searching…" status pulses opacity while a fetch is in flight (perceived responsiveness); all other states stay at full opacity.

**Two window modes (`Config.window.mode`), one widget.** The widget (`LyricsContent`) is window-agnostic; a `Loader` in `shell.qml` wraps it in one of two windows:

- **`"overlay"` (default): full-screen transparent layer-shell overlay + movable card.** `PanelWindow` + `Quickshell.Wayland` `WlrLayershell.layer: WlrLayer.Top` (layer-shell isn't tiled, so it floats; a plain `FloatingWindow` gets tiled). It fills the screen (all four anchors, `exclusiveZone: 0`, transparent); `LyricsContent` is positioned with `x`/`y`. A clickthrough `mask: Region` (explicit `x/y/width/height`, no radius) makes everything outside the card pass through to the desktop. **Dragging moves the card's `x`/`y` inside the static surface — NOT the surface via `margins`.** Moving the surface makes the compositor reconfigure it and shifts the pointer's surface-local coords mid-drag → oscillation/glitching. The drag handler reads the pointer in the static window frame via `mapToItem(null, e.x, e.y)` so card movement can't feed back into the next event. (layer-shell can't use `startSystemMove()`.)
- **`"window"`: a normal toplevel.** `FloatingWindow` — the compositor decorates/moves/resizes it (title bar, taskbar, alt-tab); we add no mask/drag/resize. `LyricsContent` fills it with `cornerRadius: 0` (a rounded card inside a square WM frame mismatches), and the window `title` reflects the track. `FloatingWindow` props used: `implicitWidth/Height` (initial size), `minimumSize`, `title`, `color`.

### Lyric fetching

Query by title + artist, falling back in this order when a source fails or has no match:

1. **LRCLIB** (`https://lrclib.net`) — primary, no API key.
2. **NetEase Cloud Music** lyrics API — fallback.
3. **Musixmatch** unofficial API — last resort (note any auth/workarounds in code).

Parse the returned LRC (time-tagged), sync to MPRIS position. **Cache fetched lyrics locally** so the same song isn't re-queried. Handle song-change cleanly: clear old lyrics, reset scroll, fetch new. When nothing is found, show "no lyrics found" with a **Retry** button (`LyricsContent.retry()` → `fetcher.fetch(..., forceFresh=true)`, which adds `--no-cache` so a cached negative is bypassed); if only unsynced plain lyrics exist, fall back to those. **During a fetch, `LyricsContent.loading` (`fetcher.loading || refetchTimer.running`) gates `isSynced`/`isPlain` to false** — otherwise the still-stale previous-song `payload` would keep the (now-cleared) lyric view shown instead of the "Searching…" loading state.

## Hard constraints

- **Not NixOS-locked.** The program itself must be packageable on Arch/Fedora/Debian/etc. — plain Python with `requirements.txt`/`pyproject.toml`, standard QML/Quickshell files, no Nix-only tooling in program logic. The `flake.nix` is *a* packaging method (devShell + a real package derivation), not *the* one.
- **Pin Quickshell via the flake, then build against that exact version's API.** Do not assume or guess a Quickshell version. Check the flake inputs for the pinned version; if none is pinned yet, ask the user to pin one before relying on any API.
- **Docs before code.** Before writing or relying on any Quickshell/QML API (and other key libs — LRCLIB API, MPRIS spec), pull current docs via **context7** for the pinned version. Confirm the idiomatic, currently-recommended way to consume MPRIS data and structure a Quickshell widget. Do not code from memory/training data — it may be outdated.
- Linux-only. No macOS/Windows support needed.

## Before touching Quickshell APIs

Pull current docs via **context7** (`/websites/quickshell_v0_3_0`) for any Quickshell/QML API not already listed under "Confirmed APIs" above. Do not code Quickshell from memory/training data — it may be outdated. Same for the LRCLIB API and MPRIS spec.
