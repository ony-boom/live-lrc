"""Read the shared JSON config (the same file the QML widget reads).

Location: ``$XDG_CONFIG_HOME/live-lrc/config.json`` (default
``~/.config/live-lrc/config.json``). The file is optional and may be partial —
missing keys fall back to defaults. Only the ``sources`` section is relevant to
the backend; the rest is theming/window config consumed by QML.
"""

from __future__ import annotations

import json
import os
from pathlib import Path


def config_path():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(
        os.path.expanduser("~"), ".config"
    )
    return Path(base) / "live-lrc" / "config.json"


def load():
    """Return the parsed config dict, or {} if absent/unreadable/invalid."""
    try:
        return json.loads(config_path().read_text("utf-8"))
    except (OSError, json.JSONDecodeError, ValueError):
        return {}


def sources():
    """Backend-relevant toggles with defaults applied."""
    s = load().get("sources") or {}
    return {
        "cache": bool(s.get("cache", True)),
        "musixmatch": bool(s.get("musixmatch", False)),
    }
