"""Tests for the huddle dashboard plugin's route layer.
Mounts the router in a bare FastAPI app under the same prefix the real dashboard uses
(xcode-project-from-linux skill: "Test plugin routes by mounting the router in a bare FastAPI
app under the same prefix" — a 401 from the real gateway proves nothing about whether a route
exists, so this is the only way to test it from here).

The feed-building logic itself (grouping, redaction, steps, etc.) is tested against fixtures in
test_feed_core.py; this file only proves the ROUTE wires to it correctly and always answers a
contract-valid shape, using a monkeypatched `feed_core.build_feed` for determinism.
"""
import sys
import time
from pathlib import Path

PLUGIN_DIR = str(Path(__file__).resolve().parents[1] / "dashboard")
sys.path.insert(0, PLUGIN_DIR)

import feed_core  # noqa: E402
import plugin_api  # noqa: E402
from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

app = FastAPI()
app.include_router(plugin_api.router, prefix="/api/plugins/huddle")
client = TestClient(app)


def test_feed_route_returns_valid_contract_shape(monkeypatch):
    monkeypatch.setattr(feed_core, "build_feed", lambda: {
        "version": 1, "generated_at": time.time(), "groups": []})
    r = client.get("/api/plugins/huddle/feed")
    assert r.status_code == 200
    body = r.json()
    assert body["version"] == 1
    assert isinstance(body["groups"], list)
    assert body["groups"] == []
    assert isinstance(body["generated_at"], float)


def test_feed_generated_at_is_recent(monkeypatch):
    monkeypatch.setattr(feed_core, "build_feed", lambda: {
        "version": 1, "generated_at": time.time(), "groups": []})
    before = time.time()
    body = client.get("/api/plugins/huddle/feed").json()
    after = time.time()
    assert before <= body["generated_at"] <= after


def test_build_feed_is_json_serializable_snake_case():
    feed = plugin_api._build_feed()
    assert set(feed.keys()) == {"version", "generated_at", "groups"}
    assert feed["version"] == 1
    assert isinstance(feed["generated_at"], float)
    assert isinstance(feed["groups"], list)


def test_feed_route_against_real_opt_data_never_500s():
    """Smoke test: hitting the real route (real default roots) must never 500, whatever is on
    this box right now — a broken/missing source degrades, it never raises through the route."""
    r = client.get("/api/plugins/huddle/feed")
    assert r.status_code == 200
    body = r.json()
    assert body["version"] == 1
    assert isinstance(body["groups"], list)
