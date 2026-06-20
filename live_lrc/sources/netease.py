"""NetEase Cloud Music lyric source (unofficial fallback).

NetEase exposes no official public lyric API; these endpoints are the
community-known ones and may change or rate-limit without notice. Everything is
isolated here so the rest of the app neither knows nor cares.

Flow: search "<title> <artist>" -> first song id -> lyric endpoint. The lyric
endpoint returns LRC text under ``lrc.lyric`` (synced) and sometimes a plain
fallback under ``klyric``/``tlyric`` which we ignore.
"""

from __future__ import annotations

from ..http import get_json

SEARCH_URL = "https://music.163.com/api/search/get"
LYRIC_URL = "https://music.163.com/api/song/lyric"

# These endpoints reject requests without a referer that looks like the site.
_HEADERS = {"Referer": "https://music.163.com/"}


def _search_song_id(title, artist):
    query = " ".join(p for p in (title, artist) if p)
    data = get_json(
        SEARCH_URL,
        params={"s": query, "type": 1, "limit": 5, "offset": 0},
        headers=_HEADERS,
    )
    try:
        songs = data["result"]["songs"]
    except (TypeError, KeyError):
        return None
    if not songs:
        return None
    return songs[0].get("id")


def fetch(title, artist=None, album=None, duration=None):
    if not title:
        return None

    song_id = _search_song_id(title, artist)
    if song_id is None:
        return None

    data = get_json(
        LYRIC_URL,
        params={"id": song_id, "lv": 1, "kv": 1, "tv": -1},
        headers=_HEADERS,
    )
    if not isinstance(data, dict):
        return None

    lrc = (data.get("lrc") or {}).get("lyric") or None
    if not lrc:
        return None

    # NetEase LRC may carry only metadata tags with no timestamps; treat a body
    # with at least one [mm:ss] timestamp as synced.
    synced = "[" in lrc and ":" in lrc
    return {
        "source": "netease",
        "synced": synced,
        "lrc": lrc if synced else None,
        "plain": None if synced else lrc,
    }
