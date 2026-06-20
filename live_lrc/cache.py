"""On-disk lyric cache under ``$XDG_CACHE_HOME/live-lrc`` (default ~/.cache).

One JSON file per track, keyed by a hash of the normalized identity so we never
re-query the same song. Negative results (no lyrics found) are cached too, with
a short TTL, so an obscure track doesn't hammer every source on every play.
"""

from __future__ import annotations

import hashlib
import json
import os
import time
from pathlib import Path

# How long to remember a "not found" before trying the network again (seconds).
NEGATIVE_TTL = 7 * 24 * 3600


def cache_dir():
    base = os.environ.get("XDG_CACHE_HOME") or os.path.join(
        os.path.expanduser("~"), ".cache"
    )
    path = Path(base) / "live-lrc"
    path.mkdir(parents=True, exist_ok=True)
    return path


def _key(title, artist, album, duration):
    # Duration is intentionally excluded: the same song reported with a slightly
    # different length by different players should share a cache entry.
    raw = "\x1f".join(
        [
            (title or "").strip().lower(),
            (artist or "").strip().lower(),
            (album or "").strip().lower(),
        ]
    )
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:32]


def _path(title, artist, album, duration):
    return cache_dir() / f"{_key(title, artist, album, duration)}.json"


def load(title, artist, album, duration, now=None):
    """Return a cached result dict, or ``None`` if absent/expired."""
    now = time.time() if now is None else now
    path = _path(title, artist, album, duration)
    try:
        data = json.loads(path.read_text("utf-8"))
    except (OSError, json.JSONDecodeError):
        return None

    # Expire negative cache entries; positive entries are kept indefinitely.
    if not data.get("found") and (now - data.get("cached_at", 0)) > NEGATIVE_TTL:
        return None
    return data


def store(title, artist, album, duration, result, now=None):
    """Persist ``result`` (the public payload) to the cache."""
    now = time.time() if now is None else now
    payload = dict(result)
    payload["cached_at"] = now
    path = _path(title, artist, album, duration)
    try:
        path.write_text(json.dumps(payload, ensure_ascii=False), "utf-8")
    except OSError:
        pass  # cache is best-effort; never fail the fetch over it
    return payload
