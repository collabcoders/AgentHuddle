"""huddle dashboard plugin — backend API.
Mounted at /api/plugins/huddle/ by the dashboard plugin system; routes ride the dashboard's
own session/token auth middleware (same pattern as the `founder-os`/`harness` plugins this
project reuses where it can — docs/design/link-probe.md).

Scaffold stub: returns an empty, contract-valid feed. The feed lane replaces `_build_feed` with
the real reader over delegation manifests / task logs / harness runs / swarm boards / the
registry (MEMORY.md "Environment & how-to"), keeping this route's shape identical to
`docs/design/feed-contract.md` so the Swift app never needs to change its decoder.
"""
from __future__ import annotations

import time

from fastapi import APIRouter

router = APIRouter()


def _build_feed() -> dict:
    """The one thing this file does: produce a JSON object matching `HuddleFeed`
    (docs/design/feed-contract.md) exactly — snake_case keys, `version` == 1, `generated_at` as
    epoch seconds. Always returns a *valid*, decodable feed, even with no groups."""
    return {
        "version": 1,
        "generated_at": time.time(),
        "groups": [],
    }


@router.get("/feed")
def get_feed() -> dict:
    return _build_feed()
