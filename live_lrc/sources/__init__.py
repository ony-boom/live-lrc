"""Lyric sources.

Each module exposes a ``fetch(title, artist, album, duration)`` function that
returns a normalized dict or ``None``:

    {
        "source": "<name>",     # which source produced this
        "synced": bool,          # True if "lrc" holds time-tagged lyrics
        "lrc": str | None,       # raw LRC text ([mm:ss.xx] ...), if synced
        "plain": str | None,     # plain unsynced lyrics, if available
    }

Returning ``None`` (or a dict with no usable lyrics) lets the driver fall
through to the next source. ``duration`` is in seconds and may be ``None``.
"""
