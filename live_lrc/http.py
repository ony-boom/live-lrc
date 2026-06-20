"""Tiny shared HTTP helper built on the stdlib (no third-party deps).

Every lyric source goes through here so timeouts, the User-Agent, and error
handling stay consistent. Network/HTTP failures return ``None`` rather than
raising, so the source driver can simply fall through to the next source.
"""

from __future__ import annotations

import json
import urllib.error
import urllib.parse
import urllib.request

# LRCLIB asks clients to identify themselves; a descriptive UA is good manners
# for the other (unofficial) endpoints too.
USER_AGENT = "live-lrc/0.1.0 (https://github.com/; Quickshell lyrics widget)"

DEFAULT_TIMEOUT = 8.0


def get(url, params=None, headers=None, timeout=DEFAULT_TIMEOUT):
    """GET ``url`` (optionally with query ``params``) and return raw text.

    Returns ``None`` on any network error, non-2xx status, or timeout.
    """
    if params:
        url = url + "?" + urllib.parse.urlencode(params)

    req = urllib.request.Request(url, method="GET")
    req.add_header("User-Agent", USER_AGENT)
    for key, value in (headers or {}).items():
        req.add_header(key, value)

    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            charset = resp.headers.get_content_charset() or "utf-8"
            return resp.read().decode(charset, errors="replace")
    except (urllib.error.URLError, urllib.error.HTTPError, OSError, ValueError):
        return None


def get_json(url, params=None, headers=None, timeout=DEFAULT_TIMEOUT):
    """GET and parse JSON. Returns ``None`` on any error (incl. bad JSON)."""
    text = get(url, params=params, headers=headers, timeout=timeout)
    if text is None:
        return None
    try:
        return json.loads(text)
    except (json.JSONDecodeError, ValueError):
        return None
