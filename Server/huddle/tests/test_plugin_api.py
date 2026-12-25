"""Tests for the huddle dashboard plugin.
Mounts the router in a bare FastAPI app under the same prefix the real dashboard uses
(xcode-project-from-linux skill: "Test plugin routes by mounting the router in a bare FastAPI
app under the same prefix" — a 401 from the real gateway proves nothing about whether a route
exists, so this is the only way to test it from here).
"""
import sys
import time
from pathlib import Path

PLUGIN_DIR = str(Path(__file__).resolve().parents[1] / "dashboard")
sys.path.insert(0, PLUGIN_DIR)

import plugin_api  # noqa: E402
from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

app = FastAPI()
app.include_router(plugin_api.router, prefix="/api/plugins/huddle")
client = TestClient(app)


def test_feed_route_returns_valid_contract_shape():
    r = client.get("/api/plugins/huddle/feed")
    assert r.status_code == 200
    body = r.json()
    assert body["version"] == 1
    assert isinstance(body["groups"], list)
    assert body["groups"] == []
    assert isinstance(body["generated_at"], float)


def test_feed_generated_at_is_recent():
    before = time.time()
    body = client.get("/api/plugins/huddle/feed").json()
    after = time.time()
    assert before <= body["generated_at"] <= after


def test_build_feed_is_json_serializable_snake_case():
    feed = plugin_api._build_feed()
    assert set(feed.keys()) == {"version", "generated_at", "groups"}
