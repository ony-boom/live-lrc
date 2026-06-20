"""LRCLIB lyric source — https://lrclib.net (primary, no API key).

Strategy:
  1. ``GET /api/get`` for an exact match (artist + track + album + duration).
     This is the cheapest, most accurate path when duration is known.
  2. On miss, ``GET /api/search?q=`` and pick the best candidate, preferring a
     result that has synced lyrics and whose duration is closest to ours.

Both endpoints return objects with ``syncedLyrics`` (LRC) and ``plainLyrics``.
"""

from __future__ import annotations

from ..http import get_json

BASE = "https://lrclib.net/api"


def _normalize(item):
    """Turn an LRCLIB result object into our normalized dict, or None."""
    if not isinstance(item, dict):
        return None
    synced = item.get("syncedLyrics") or None
    plain = item.get("plainLyrics") or None
    if not synced and not plain:
        return None
    return {
        "source": "lrclib",
        "synced": bool(synced),
        "lrc": synced,
        "plain": plain,
    }


def _from_search(title, artist, duration):
    params = {"track_name": title}
    if artist:
        params["artist_name"] = artist
    results = get_json(f"{BASE}/search", params=params)
    if not isinstance(results, list) or not results:
        return None

    def score(item):
        # Prefer synced, then closeness in duration when both are known.
        has_synced = 1 if item.get("syncedLyrics") else 0
        item_dur = item.get("duration")
        if duration and item_dur:
            closeness = -abs(float(item_dur) - float(duration))
        else:
            closeness = 0
        return (has_synced, closeness)

    best = max(results, key=score)
    return _normalize(best)


def fetch(title, artist=None, album=None, duration=None):
    if not title:
        return None

    params = {"track_name": title}
    if artist:
        params["artist_name"] = artist
    if album:
        params["album_name"] = album
    if duration:
        params["duration"] = int(round(float(duration)))

    exact = get_json(f"{BASE}/get", params=params)
    result = _normalize(exact)
    if result and result["synced"]:
        return result

    # Exact lookup missed or only had plain lyrics — try search for a synced hit.
    searched = _from_search(title, artist, duration)
    if searched and searched["synced"]:
        return searched

    # Fall back to whatever plain lyrics we did find (exact preferred).
    return result or searched
