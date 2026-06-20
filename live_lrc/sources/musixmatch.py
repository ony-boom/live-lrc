"""Musixmatch lyric source (last resort, unofficial — disabled by default).

Musixmatch has no free public API. The path that works without a paid plan is
the mobile app's hidden ``apic-desktop`` endpoint, which requires a session
``usertoken`` obtained via ``token.get``. Tokens are rate-limited and the whole
arrangement is fragile and arguably against their ToS, so this source is OFF
unless the caller explicitly opts in (``--enable-musixmatch`` /
``LIVE_LRC_MUSIXMATCH_TOKEN``).

It is implemented as a best-effort stub: if a token is available it attempts the
real request; otherwise it cleanly returns ``None`` so the driver moves on.
"""

from __future__ import annotations

import os

from ..http import get_json

BASE = "https://apic-desktop.musixmatch.com/ws/1.1"

# Pretend to be the desktop app; the endpoint blocks generic user agents.
_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"
    ),
    "Referer": "https://www.musixmatch.com/",
}


def _get_token():
    """Return a usertoken from the environment, or try to mint one."""
    token = os.environ.get("LIVE_LRC_MUSIXMATCH_TOKEN")
    if token:
        return token
    data = get_json(
        f"{BASE}/token.get",
        params={"app_id": "web-desktop-app-v1.0"},
        headers=_HEADERS,
    )
    try:
        return data["message"]["body"]["user_token"]
    except (TypeError, KeyError):
        return None


def fetch(title, artist=None, album=None, duration=None, enabled=False):
    # Opt-in only: the driver passes enabled=True when --enable-musixmatch is set.
    if not enabled or not title:
        return None

    token = _get_token()
    if not token:
        return None

    params = {
        "app_id": "web-desktop-app-v1.0",
        "usertoken": token,
        "q_track": title,
        "q_artist": artist or "",
        "format": "json",
    }
    data = get_json(
        f"{BASE}/matcher.subtitle.get", params=params, headers=_HEADERS
    )
    try:
        body = data["message"]["body"]["subtitle"]
        lrc = body["subtitle_body"] or None
    except (TypeError, KeyError):
        lrc = None

    if not lrc:
        return None
    return {"source": "musixmatch", "synced": True, "lrc": lrc, "plain": None}
