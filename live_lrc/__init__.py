"""live_lrc — fetch time-synced (LRC) lyrics for the currently-playing track.

The package is a thin, stdlib-only lyric fetcher invoked one-shot by the
Quickshell QML widget on each song change. MPRIS detection and playback-position
sync are handled natively in QML; this side only does HTTP + caching.
"""

__version__ = "0.1.0"
