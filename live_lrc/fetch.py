"""One-shot lyric fetcher CLI.

Invoked by the Quickshell widget on each song change:

    python3 -m live_lrc.fetch --title "Song" --artist "Artist" \
            --album "Album" --duration 212

Prints a single JSON object to stdout and exits 0 (even on "not found", so the
QML side only has to parse one shape). Tries cache first, then each source in
order, preferring the first *synced* result; otherwise keeps the best plain
lyrics seen. Result is cached (including negatives).

Output shape:
    {
      "found": bool,
      "synced": bool,
      "source": str | null,    # "lrclib" | "netease" | "musixmatch" | "cache"
      "lrc": str | null,        # LRC text when synced
      "plain": str | null,      # plain lyrics when available
      "title": str, "artist": str, "album": str
    }
"""

from __future__ import annotations

import argparse
import json
import sys

from . import cache, config
from .sources import lrclib, musixmatch, netease


def _not_found(title, artist, album):
    return {
        "found": False,
        "synced": False,
        "source": None,
        "lrc": None,
        "plain": None,
        "title": title,
        "artist": artist,
        "album": album,
    }


def fetch(title, artist=None, album=None, duration=None,
          use_cache=True, enable_musixmatch=False):
    """Return the result payload dict for the given track."""
    if use_cache:
        cached = cache.load(title, artist, album, duration)
        if cached is not None:
            return cached

    best = None  # best plain-only result seen, used if no synced hit appears

    def run(source_fetch, **kwargs):
        try:
            return source_fetch(title, artist, album, duration, **kwargs)
        except Exception:
            # A misbehaving source must never break the chain.
            return None

    candidates = [
        (lrclib.fetch, {}),
        (netease.fetch, {}),
        (musixmatch.fetch, {"enabled": enable_musixmatch}),
    ]

    for source_fetch, kwargs in candidates:
        result = run(source_fetch, **kwargs)
        if not result:
            continue
        if result.get("synced") and result.get("lrc"):
            payload = {
                "found": True,
                "synced": True,
                "source": result["source"],
                "lrc": result["lrc"],
                "plain": result.get("plain"),
                "title": title, "artist": artist, "album": album,
            }
            if use_cache:
                payload = cache.store(title, artist, album, duration, payload)
            return payload
        # Hold onto plain lyrics but keep looking for a synced source.
        if best is None and result.get("plain"):
            best = result

    if best is not None:
        payload = {
            "found": True,
            "synced": False,
            "source": best["source"],
            "lrc": None,
            "plain": best["plain"],
            "title": title, "artist": artist, "album": album,
        }
    else:
        payload = _not_found(title, artist, album)

    if use_cache:
        payload = cache.store(title, artist, album, duration, payload)
    return payload


def main(argv=None):
    parser = argparse.ArgumentParser(
        prog="live_lrc.fetch",
        description="Fetch synced (LRC) lyrics for a track; print JSON.",
    )
    parser.add_argument("--title", required=True)
    parser.add_argument("--artist", default="")
    parser.add_argument("--album", default="")
    parser.add_argument(
        "--duration", type=float, default=None,
        help="Track length in seconds (improves LRCLIB match accuracy).",
    )
    parser.add_argument(
        "--no-cache", action="store_true",
        help="Bypass the on-disk cache (overrides config).",
    )
    parser.add_argument(
        "--enable-musixmatch", action="store_true",
        help="Allow the unofficial Musixmatch last-resort source (overrides config).",
    )
    args = parser.parse_args(argv)

    # Defaults come from the shared config file; CLI flags override.
    cfg = config.sources()
    use_cache = cfg["cache"] and not args.no_cache
    enable_musixmatch = args.enable_musixmatch or cfg["musixmatch"]

    payload = fetch(
        title=args.title,
        artist=args.artist or None,
        album=args.album or None,
        duration=args.duration,
        use_cache=use_cache,
        enable_musixmatch=enable_musixmatch,
    )

    # Strip the internal cache timestamp from stdout output.
    payload = {k: v for k, v in payload.items() if k != "cached_at"}
    json.dump(payload, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
