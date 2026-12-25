"""huddle dashboard plugin — backend API.
Mounted at /api/plugins/huddle/ by the dashboard plugin system; routes ride the dashboard's
own session/token auth middleware (same pattern as the `founder-os`/`harness` plugins this
project reuses where it can — docs/design/link-probe.md). Deliberately read-only: it opens
files, writes nothing, runs no command, calls no model (Server/huddle/README.md).

All real logic lives in `feed_core.py` as pure, injectable-root functions so it can be tested
with fixture directories; this file is only the route.
"""
from __future__ import annotations

import sys
from pathlib import Path

from fastapi import APIRouter

# The dashboard plugin loader execs this file via importlib.util.spec_from_file_location with
# no package context and does not add its directory to sys.path (hermes_cli/plugin_host_child.py
# `_import_asgi_app`), so a bare `import feed_core` would only work by accident. Add this file's
# own directory first (harmless if the test harness already did it).
_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)
import feed_core  # noqa: E402

router = APIRouter()


def _build_feed() -> dict:
    """The one thing this route serves: a JSON object matching `HuddleFeed`
    (docs/design/feed-contract.md) exactly — snake_case keys, `version` == 1, `generated_at` as
    epoch seconds. Always returns a *valid*, decodable feed, even with no groups."""
    return feed_core.build_feed()


@router.get("/feed")
def get_feed() -> dict:
    return _build_feed()
