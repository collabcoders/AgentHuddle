"""Tests for feed_core.py — pure functions, fixture directories, no network, no real writes.

Mirrors the brief's test shape: fixture folders for the unit tests, plus ONE read-only run
against the real /opt/data (test_build_feed_real_opt_data), called as a plain Python function.
"""
from __future__ import annotations

import json
import os
import sqlite3
import sys
import time
from pathlib import Path

PLUGIN_DIR = str(Path(__file__).resolve().parents[1] / "dashboard")
sys.path.insert(0, PLUGIN_DIR)

import feed_core  # noqa: E402


# --------------------------------------------------------------------------------- redaction

def test_redact_github_and_slack_tokens():
    assert "[redacted]" in feed_core.redact("token ghp_abcdefghijklmnopqrstuvw123 here")
    assert "[redacted]" in feed_core.redact("slack xoxb-1234567890-abcdefghij here")


def test_redact_aws_and_jwt_and_bearer():
    assert "[redacted]" in feed_core.redact("key AKIA" + "A" * 16 + " rest")
    jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dQw4w9WgXcQdQw4w9WgXcQ"
    assert "[redacted]" in feed_core.redact(f"auth={jwt}")
    assert "[redacted]" in feed_core.redact("Authorization: Bearer abc.def.ghi1234567")


def test_redact_key_password_and_credential_url():
    assert "[redacted]" in feed_core.redact("set api_key=sk-liveSECRETVALUE1234 now")
    assert "[redacted]" in feed_core.redact("db password=hunter2hunter2 connect")
    assert "[redacted]" in feed_core.redact("https://user:supersecretpw@example.com/path")


def test_redact_private_key_block():
    block = "-----BEGIN RSA PRIVATE KEY-----\nMIIBOgIBAAJBAK\n-----END RSA PRIVATE KEY-----"
    out = feed_core.redact(f"before {block} after")
    assert "MIIBOgIBAAJBAK" not in out
    assert "[redacted-private-key]" in out


def test_redact_env_var_named_token_or_secret():
    out = feed_core.redact('SLACK_BOT_TOKEN="xoxb-9999999999-verysecretvalue"')
    assert "verysecretvalue" not in out
    out2 = feed_core.redact("MY_SECRET=topvalue123")
    assert "topvalue123" not in out2
    # A plain word containing "key" as a substring of an unrelated var is still caught by design
    # (name just needs to CONTAIN KEY/TOKEN/SECRET/PASSWORD per the brief).
    out3 = feed_core.redact("STRIPE_API_KEY=sk_live_abcdefgh123456")
    assert "sk_live_abcdefgh123456" not in out3


def test_redact_before_truncation_boundary():
    """A secret split across a later truncation cut must already be gone: redact happens on the
    full text, before any length cap is applied (never the other way around)."""
    secret = "ghp_" + "a" * 36
    padding = "x" * (feed_core.MAX_TERMINAL_OUTPUT - 10) + " "  # real boundary before the token
    text = padding + secret  # the secret straddles where a naive truncate-then-redact would cut
    redacted = feed_core.redact(text)
    capped = redacted[: feed_core.MAX_TERMINAL_OUTPUT]
    assert "ghp_" not in capped
    assert secret not in capped


def test_redact_non_string_input_never_raises():
    assert feed_core.redact(None) == ""
    assert feed_core.redact(123) == ""


# ------------------------------------------------------------------------------------- origin

def test_parse_origin_slack_group():
    o = feed_core.parse_origin("agent:main:slack:group:T0BQ:C0D0:1798205282.014809")
    assert o == {"platform": "slack", "kind": "group", "scope": "T0BQ",
                 "channel": "C0D0", "thread": "1798205282.014809"}


def test_parse_origin_dm_has_no_channel():
    o = feed_core.parse_origin("agent:main:slack:dm:T0BQ:D0BQ")
    assert o["kind"] == "dm"
    assert o["channel"] == ""


def test_parse_origin_empty_or_none_never_raises():
    assert feed_core.parse_origin(None)["platform"] == ""
    assert feed_core.parse_origin("")["channel"] == ""


# ----------------------------------------------------------------------------------- registry

REGISTRY_FIXTURE = """# Project Registry

## Channel index
- C0D017UCTS9 \u2192 agent-huddle (#agent-huddle; AgentHuddle)
- C0BRV7C41R9 \u2192 brainstorming (#brainstorming, no project)

## agent-huddle
- Status: active
- Path: /opt/data/projects/agent-huddle

## other-project
- Status: paused
"""


def test_registry_channel_map_and_section_title(tmp_path):
    reg = tmp_path / "registry.md"
    reg.write_text(REGISTRY_FIXTURE, encoding="utf-8")
    group_id, title = feed_core.project_title_for_channel("C0D017UCTS9", str(reg))
    assert group_id == "agent-huddle"
    assert title == "agent-huddle"  # section header text wins over prettified slug


def test_registry_unmatched_channel_returns_empty_marker(tmp_path):
    reg = tmp_path / "registry.md"
    reg.write_text(REGISTRY_FIXTURE, encoding="utf-8")
    group_id, title = feed_core.project_title_for_channel("C0UNKNOWN", str(reg))
    assert (group_id, title) == ("", "")


def test_registry_missing_file_degrades(tmp_path):
    missing = tmp_path / "nope.md"
    group_id, title = feed_core.project_title_for_channel("C0D0", str(missing))
    assert (group_id, title) == ("", "")


def test_prettify_slug():
    assert feed_core._prettify_slug("agent-huddle") == "Agent Huddle"
    assert feed_core._prettify_slug("mixemergency_api") == "Mixemergency Api"


# -------------------------------------------------------------------------------- sessions.json

def test_channel_name_fallback(tmp_path):
    sessions = tmp_path / "sessions.json"
    key = "agent:main:slack:group:T0:C0X:123.456"
    sessions.write_text(json.dumps({key: {"origin": {"chat_name": "my-channel"}}}), encoding="utf-8")
    name = feed_core.channel_name_fallback(key, "C0X", str(sessions))
    assert name == "my-channel"


def test_channel_name_fallback_missing_file(tmp_path):
    missing = tmp_path / "nope.json"
    assert feed_core.channel_name_fallback("k", "C0X", str(missing)) == ""


# ----------------------------------------------------------------------------------- log parsing

SAMPLE_LOG = """=== Hermes subagent live transcript ===
delegation: deleg_test   task: 0
goal: do a thing
started: 2026-12-25 12:42:21
========================================
12:42:21 user     | kickoff: do a thing
12:42:22 start    | do a thing
12:42:26 tool     | -> terminal(git status --short)
12:42:27 result   | terminal ok 0.7s: {"output": "clean tree", "exit_code": 0, "error": null}
12:42:31 tool     | -> read_file(Server/huddle/handoff.md)
12:42:31 result   | read_file ok 0.0s: {"content": "..."}
12:42:35 tool     | -> patch(Server/huddle/dashboard/plugin_api.py)
12:42:36 result   | patch ok 0.1s: {"diff": "..."}
12:42:40 think    | PROGRESS: 40% \u2014 parser done, 12/12 tests green
12:42:40 assistant| PROGRESS: 40% \u2014 parser done, 12/12 tests green
"""


def test_parse_log_lines_skips_header_and_matches_rows():
    lines = feed_core._parse_log_lines(SAMPLE_LOG)
    roles = [role for _, role, _ in lines]
    assert "tool" in roles and "result" in roles
    assert all(len(ts) == 8 for ts, _, _ in lines)


def test_build_steps_kind_and_label_and_cap():
    lines = feed_core._parse_log_lines(SAMPLE_LOG)
    steps = feed_core.build_steps(lines)
    kinds = [s["kind"] for s in steps]
    assert kinds == ["terminal", "read", "edit"]
    assert steps[1]["label"] == "Read handoff.md"   # path reduced to basename
    assert steps[-1]["state"] == "running"
    assert steps[0]["state"] == "done"


def test_build_steps_caps_at_twelve():
    lines = []
    for i in range(20):
        lines.append((f"00:00:{i:02d}", "tool", f"-> read_file(file{i}.txt)"))
    steps = feed_core.build_steps(lines)
    assert len(steps) == feed_core.MAX_STEPS
    assert steps[-1]["label"] == "Read file19.txt"


def test_build_terminal_pairs_command_and_output():
    lines = feed_core._parse_log_lines(SAMPLE_LOG)
    term = feed_core.build_terminal(lines)
    assert term == {"command": "git status --short", "output": "clean tree"}


def test_build_terminal_none_when_no_terminal_call():
    lines = feed_core._parse_log_lines(SAMPLE_LOG.replace("terminal(", "notterminal("))
    assert feed_core.build_terminal(lines) is None


def test_build_terminal_redacts_and_caps_output():
    long_secret_output = "x" * 10 + " ghp_" + "b" * 40 + " " + "y" * 3000
    lines = [
        ("00:00:00", "tool", "-> terminal(cat secrets.txt)"),
        ("00:00:01", "result",
         'terminal ok 0.1s: ' + json.dumps({"output": long_secret_output, "exit_code": 0})),
    ]
    term = feed_core.build_terminal(lines)
    assert "ghp_" not in term["output"]
    assert len(term["output"]) <= feed_core.MAX_TERMINAL_OUTPUT


def test_build_progress_finds_latest_percent():
    lines = feed_core._parse_log_lines(SAMPLE_LOG)
    progress = feed_core.build_progress(lines)
    assert progress["percent"] == 40
    assert "parser done" in progress["label"]


def test_build_progress_none_when_absent():
    lines = [("00:00:00", "assistant", "no progress here")]
    assert feed_core.build_progress(lines) is None


# -------------------------------------------------------------------------------- timestamps

def test_compute_timestamps_simple(tmp_path):
    lines = [("12:42:21", "user", ""), ("12:42:40", "assistant", "")]
    working_since, updated_at = feed_core.compute_timestamps(
        "2026-12-25 12:42:21", lines, now=time.time())
    assert updated_at - working_since == 19


def test_compute_timestamps_midnight_rollover():
    lines = [("23:59:50", "tool", ""), ("00:00:05", "tool", "")]
    working_since, updated_at = feed_core.compute_timestamps(
        "2026-12-25 23:59:00", lines, now=time.time())
    assert updated_at > working_since
    assert (updated_at - working_since) == (24 * 3600 - 23 * 3600 - 59 * 60 + 5 - 50 + 50)  # sanity below
    # simpler, direct check: the rollover line must land the next day, i.e. > 15 seconds later
    assert updated_at - working_since > 60


def test_compute_timestamps_bad_date_degrades():
    now = time.time()
    working_since, updated_at = feed_core.compute_timestamps(None, [], now=now)
    assert working_since == now and updated_at == now


# ------------------------------------------------------------------------------- role/title/state

def test_task_role_review_and_qa_are_reviewer():
    assert feed_core.task_role("PM review of a commit") == "reviewer"
    assert feed_core.task_role("Independent QA pass") == "reviewer"
    assert feed_core.task_role("Build lane `server`") == "developer"


def test_task_title_extracts_lane_id():
    goal = "Build lane `server` (read-only team feed plugin). read_file(...) first"
    assert feed_core.task_title(goal) == "server"


def test_task_title_falls_back_to_headline_without_paths():
    goal = "Fix /opt/data/projects/foo/Bar.swift crash on launch. Then verify."
    title = feed_core.task_title(goal)
    assert "/opt/data" not in title
    assert title.startswith("Fix")


def test_task_state_mapping():
    now = time.time()
    assert feed_core.task_state("completed", now, now) == "done"
    assert feed_core.task_state("error", now, now) == "failed"
    assert feed_core.task_state("timeout", now, now) == "failed"
    assert feed_core.task_state("interrupted", now, now) == "failed"
    assert feed_core.task_state("running", now, now) == "working"


def test_task_state_stale_running_not_shown_as_working():
    now = time.time()
    stale_updated = now - feed_core.STALE_WORKING_S - 60
    assert feed_core.task_state("running", stale_updated, now) == "idle"


def test_slack_link_form():
    link = feed_core.slack_link("C0D0", "123.456")
    assert link == "https://slack.com/app_redirect?channel=C0D0&message_ts=123.456"
    assert feed_core.slack_link(None, "123.456") is None
    assert feed_core.slack_link("C0D0", None) is None


# ---------------------------------------------------------------------------------- end to end

def _make_state_db(path, delegations, sessions=(), messages=()):
    con = sqlite3.connect(path)
    con.execute("""CREATE TABLE async_delegations (
        delegation_id TEXT PRIMARY KEY, origin_session TEXT, parent_session_id TEXT,
        state TEXT, dispatched_at REAL, completed_at REAL, updated_at REAL)""")
    con.execute("""CREATE TABLE sessions (
        id TEXT PRIMARY KEY, display_name TEXT, last_activity_at REAL)""")
    con.execute("""CREATE TABLE messages (
        id INTEGER PRIMARY KEY, session_id TEXT, role TEXT, content TEXT, timestamp REAL)""")
    con.executemany(
        "INSERT INTO async_delegations VALUES (?,?,?,?,?,?,?)", delegations)
    con.executemany("INSERT INTO sessions VALUES (?,?,?)", sessions)
    con.executemany("INSERT INTO messages VALUES (?,?,?,?,?)", messages)
    con.commit()
    con.close()


def _make_delegation(root, delegation_id, started, goal, status="running"):
    d = Path(root) / delegation_id
    d.mkdir(parents=True, exist_ok=True)
    manifest = {
        "delegation_id": delegation_id, "started": started, "task_count": 1,
        "tasks": [{"index": 0, "goal": goal, "log": str(d / "task-0.log"), "status": status}],
    }
    (d / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    (d / "task-0.log").write_text(SAMPLE_LOG, encoding="utf-8")


def test_build_feed_end_to_end(tmp_path):
    now = time.time()
    deleg_root = tmp_path / "deleg"
    _make_delegation(deleg_root, "deleg_x", "2026-12-25 12:42:21",
                      "Build lane `server` (read-only team feed plugin). first.")
    db_path = tmp_path / "state.db"
    _make_state_db(
        str(db_path),
        delegations=[("deleg_x", "agent:main:slack:group:T0:C0HUD:111.222",
                      "sess-pm-1", "running", now - 10, None, now - 1)],
        sessions=[("sess-pm-1", "Johnny5", now - 1)],
        messages=[(1, "sess-pm-1", "assistant", "PROGRESS: 55% \u2014 wiring routes", now - 2)],
    )
    registry = tmp_path / "registry.md"
    registry.write_text("- C0HUD \u2192 agent-huddle (#agent-huddle)\n\n## agent-huddle\n", encoding="utf-8")
    sessions_json = tmp_path / "sessions.json"
    sessions_json.write_text("{}", encoding="utf-8")

    feed = feed_core.build_feed(roots={
        "delegation_root": str(deleg_root), "state_db": str(db_path),
        "registry_path": str(registry), "sessions_json": str(sessions_json),
        "harness_runs_root": str(tmp_path / "runs"), "progress_root": str(tmp_path / "progress"),
    }, now=now)

    assert feed["version"] == 1
    assert isinstance(feed["generated_at"], float)
    assert len(feed["groups"]) == 1
    group = feed["groups"][0]
    assert group["id"] == "agent-huddle"
    assert group["slack_url"] == "https://slack.com/app_redirect?channel=C0HUD&message_ts=111.222"
    roles = [a["role"] for a in group["agents"]]
    assert roles[0] == "pm"
    assert "developer" in roles
    worker = next(a for a in group["agents"] if a["role"] == "developer")
    assert worker["title"] == "server"
    assert worker["requests"] == []
    assert worker["steps"] and worker["steps"][0]["kind"] == "terminal"


def test_build_feed_empty_roots_returns_valid_shape(tmp_path):
    feed = feed_core.build_feed(roots={
        "delegation_root": str(tmp_path / "nope"), "state_db": str(tmp_path / "nope.db"),
        "registry_path": str(tmp_path / "nope.md"), "sessions_json": str(tmp_path / "nope.json"),
        "harness_runs_root": str(tmp_path / "runs"), "progress_root": str(tmp_path / "progress"),
    })
    assert feed["version"] == 1
    assert feed["groups"] == []


def test_build_feed_skips_broken_manifest(tmp_path):
    deleg_root = tmp_path / "deleg"
    bad = deleg_root / "deleg_bad"
    bad.mkdir(parents=True)
    (bad / "manifest.json").write_text("{not json", encoding="utf-8")
    db_path = tmp_path / "state.db"
    _make_state_db(str(db_path), delegations=[
        ("deleg_bad", "agent:main:slack:group:T0:C0X:1.1", None, "running", time.time(), None, time.time())
    ])
    feed = feed_core.build_feed(roots={
        "delegation_root": str(deleg_root), "state_db": str(db_path),
        "registry_path": str(tmp_path / "nope.md"), "sessions_json": str(tmp_path / "nope.json"),
        "harness_runs_root": str(tmp_path / "runs"), "progress_root": str(tmp_path / "progress"),
    })
    assert feed["groups"] == []   # the broken manifest contributed nothing, and nothing crashed


def test_build_feed_performance_200_delegations(tmp_path):
    now = time.time()
    deleg_root = tmp_path / "deleg"
    rows = []
    for i in range(200):
        did = f"deleg_{i:04d}"
        _make_delegation(deleg_root, did, "2026-12-25 12:42:21", f"Build lane `w{i}` first.")
        rows.append((did, f"agent:main:slack:group:T0:C0HUD:{i}.0", None, "running",
                      now - 5, None, now - 1))
    db_path = tmp_path / "state.db"
    _make_state_db(str(db_path), delegations=rows)
    registry = tmp_path / "registry.md"
    registry.write_text("- C0HUD \u2192 agent-huddle (#agent-huddle)\n", encoding="utf-8")
    sessions_json = tmp_path / "sessions.json"
    sessions_json.write_text("{}", encoding="utf-8")

    feed_core._mtime_cache.clear()
    started = time.perf_counter()
    feed = feed_core.build_feed(roots={
        "delegation_root": str(deleg_root), "state_db": str(db_path),
        "registry_path": str(registry), "sessions_json": str(sessions_json),
        "harness_runs_root": str(tmp_path / "runs"), "progress_root": str(tmp_path / "progress"),
    }, now=now)
    elapsed = time.perf_counter() - started

    assert len(feed["groups"][0]["agents"]) == 200
    assert elapsed < 0.2, f"200 delegations took {elapsed:.3f}s, must be under 200ms"


# ----------------------------------------------------------------- the one real /opt/data read

def test_build_feed_real_opt_data():
    """ONE read-only run against the real /opt/data, as a plain Python function call (no HTTP,
    no mounted router). Reports counts/timing/group titles only — never log content."""
    if not os.path.isdir("/opt/data/cache/delegation/live"):
        return  # this box has no real delegation cache: nothing to prove here
    started = time.perf_counter()
    feed = feed_core.build_feed()
    elapsed = time.perf_counter() - started
    assert feed["version"] == 1
    assert isinstance(feed["groups"], list)
    for group in feed["groups"]:
        assert isinstance(group["title"], str) and group["title"]
        for agent in group["agents"]:
            assert agent["state"] in ("working", "needs_permission", "asks_question",
                                       "done", "failed", "idle")
            assert agent["requests"] == []
    print(f"real /opt/data: {len(feed['groups'])} group(s) in {elapsed:.3f}s: "
          + ", ".join(g["title"] for g in feed["groups"]))
    assert elapsed < 2.0
