"""huddle dashboard plugin — pure, read-only feed builder.

Everything here is a pure function over injectable paths: no writes, no subprocess, no model
call, no import of the running gateway. ``build_feed`` never raises — a broken or half-written
source file is skipped, never fatal, so the route always answers a contract-valid feed
(``docs/design/feed-contract.md``).

Sources (see ``docs/design/feed-contract.md`` and the lane brief for why each one is read):
  - ``/opt/data/state.db`` (read-only SQLite, same file ``founder-os`` already reads this way):
    ``async_delegations`` for delegation -> origin session / parent session, and ``sessions`` +
    ``messages`` for the PM row's own progress line.
  - ``/opt/data/cache/delegation/live/<id>/manifest.json`` + ``task-N.log``: one row per running
    or recently-finished subagent task; the log's tool-call lines are the only place step-level
    detail (and terminal snapshots) live.
  - ``/opt/data/dev-team/registry.md``: the "Channel -> project" index at the top maps a Slack
    channel to a project/group name.
  - ``/opt/data/sessions/sessions.json``: fallback channel display name when the channel is not
    (yet) in the registry.

Reused, not imported, from sibling plugins (see ``Server/huddle/README.md`` for why):
  - ``founder-os/dashboard/founder_core.py``'s ``parse_registry`` shape inspired
    ``_registry_channel_map``/``_registry_sections`` below (same ``## name`` / ``- key: value``
    registry.md grammar). Not imported directly: ``founder-os`` may be disabled independently of
    `huddle`, and the channel-index block this lane needs is a different part of the same file
    that ``founder-os``'s parser does not read.
  - ``harness/dashboard/plugin_api.py``'s pattern (read-only, degrade-don't-raise, injectable
    roots, a thin router over pure functions) is followed directly.
"""
from __future__ import annotations

import json
import os
import re
import sqlite3
import time
from pathlib import Path
from typing import Any, Optional

# --------------------------------------------------------------------------------------- roots

DEFAULT_ROOTS = {
    "delegation_root": "/opt/data/cache/delegation/live",
    "harness_runs_root": "/opt/data/dev-team/harness/runs",
    "progress_root": "/opt/data/cache/progress",
    "sessions_json": "/opt/data/sessions/sessions.json",
    "registry_path": "/opt/data/dev-team/registry.md",
    "state_db": "/opt/data/state.db",
}

ACTIVE_WINDOW_S = 24 * 3600          # "only agents active in the last 24 hours"
STALE_WORKING_S = 30 * 60            # a manifest saying running whose log hasn't moved this long
TAIL_BYTES = 16_384                  # tail read size for a task log (never read the whole file)
MAX_TERMINAL_OUTPUT = 2048           # TerminalSnapshot.output cap, post-redaction
MAX_STEPS = 12

# ------------------------------------------------------------------------------------ redaction

_SECRET_PATTERNS = [
    re.compile(r"\bghp_[A-Za-z0-9]{20,}\b"),
    re.compile(r"\bgithub_pat_[A-Za-z0-9_]{20,}\b"),
    re.compile(r"\bsk-[A-Za-z0-9_-]{16,}\b"),
    re.compile(r"\bxox[baprs]-[A-Za-z0-9-]{10,}\b"),
    re.compile(r"\bAKIA[0-9A-Z]{16}\b"),                      # AWS access key id
    re.compile(r"\baws_secret_access_key\s*[=:]\s*\S+", re.I),
    re.compile(r"\bey[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b"),  # JWT
    re.compile(r"\bBearer\s+\S+", re.I),
    re.compile(r"\b[A-Za-z0-9_]*key\s*=\s*\S+", re.I),
    re.compile(r"\b[A-Za-z0-9_]*password\s*=\s*\S+", re.I),
    re.compile(r"\b[a-zA-Z][a-zA-Z0-9+.-]*://[^\s/:@]+:[^\s/:@]+@\S+"),  # URL with credentials
]
_PRIVATE_KEY_BLOCK = re.compile(
    r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?-----END [A-Z0-9 ]*PRIVATE KEY-----",
    re.S,
)
# Any VALUE of an env-style assignment whose NAME contains KEY/TOKEN/SECRET/PASSWORD
# (e.g. "SLACK_BOT_TOKEN=xoxb-...", "API_KEY: abc123"). Case-insensitive name, greedy enough to
# catch quoted or bare values up to the next whitespace.
_ENV_VALUE = re.compile(
    r"\b([A-Za-z_][A-Za-z0-9_]*(?:KEY|TOKEN|SECRET|PASSWORD)[A-Za-z0-9_]*)\s*[=:]\s*"
    r"(\"[^\"]*\"|'[^']*'|\S+)",
    re.I,
)


def redact(text: Optional[str]) -> str:
    """Redact BEFORE any truncation ever happens — a secret split across a later cut is still a
    secret. Never raises; a non-string input becomes ``""``."""
    if not isinstance(text, str) or not text:
        return ""
    out = _PRIVATE_KEY_BLOCK.sub("[redacted-private-key]", text)
    out = _ENV_VALUE.sub(lambda m: f"{m.group(1)}=[redacted]", out)
    for pat in _SECRET_PATTERNS:
        out = pat.sub("[redacted]", out)
    return out


# -------------------------------------------------------------------------------------- caching

_mtime_cache: dict[tuple, tuple[float, Any]] = {}


def _cached_by_mtime(name: str, path: str, build):
    """``build(path)`` memoized by the file's mtime, keyed by ``(name, path)`` — ``name`` is the
    caller's own identity (e.g. ``"registry_channel_map"``) so two different parsers reading the
    same file never collide on one cache slot. A missing/unreadable file clears any stale entry
    and calls ``build`` itself (which degrades)."""
    key = (name, path)
    try:
        mtime = os.path.getmtime(path)
    except OSError:
        _mtime_cache.pop(key, None)
        return build(path)
    hit = _mtime_cache.get(key)
    if hit is not None and hit[0] == mtime:
        return hit[1]
    value = build(path)
    _mtime_cache[key] = (mtime, value)
    return value


# ------------------------------------------------------------------------------------- registry

_CHANNEL_LINE = re.compile(r"^-\s*([A-Z0-9]+)\s*\u2192\s*([^\s(]+)")
_SECTION_HEADER = re.compile(r"^##\s+(.+)$")


def _parse_registry_channel_map(path: str) -> dict:
    """Channel id -> project slug, from registry.md's "Channel -> project index" lines
    (``- <CHANNEL-ID> \u2192 <project>``, wherever they are — on this box they sit under their own
    "## " header, same as every project section, so this scans the whole file rather than
    stopping at the first header). Degrades to {} on any read error."""

    def build(p: str) -> dict:
        out: dict[str, str] = {}
        try:
            with open(p, encoding="utf-8") as fh:
                for line in fh:
                    m = _CHANNEL_LINE.match(line.strip())
                    if m:
                        out[m.group(1)] = m.group(2).rstrip(".,;")
        except OSError:
            return {}
        return out

    return _cached_by_mtime("registry_channel_map", path, build)


def _parse_registry_sections(path: str) -> dict:
    """slug (from the "## " header, lowercased) -> its fields, ported from
    ``founder-os/dashboard/founder_core.py:parse_registry`` (same registry.md grammar: a
    "## name" header starts a project, "- key: value" lines under it are its fields). Used here
    only as a fallback display title; degrades to {} on any read error."""

    def build(p: str) -> dict:
        out: dict[str, dict] = {}
        try:
            with open(p, encoding="utf-8") as fh:
                text = fh.read()
        except OSError:
            return {}
        cur = None
        in_comment = False
        for line in text.splitlines():
            s = line.strip()
            if "<!--" in s:
                in_comment = True
            if in_comment:
                if "-->" in s:
                    in_comment = False
                continue
            m = _SECTION_HEADER.match(s)
            if m:
                name = m.group(1).strip()
                cur = {"title": name}
                out[name.lower()] = cur
            elif cur is not None and s.startswith("- ") and ":" in s:
                key, _, val = s[2:].partition(":")
                cur.setdefault(key.strip().lower().replace(" ", "_"), val.strip())
        return out

    return _cached_by_mtime("registry_sections", path, build)


def _prettify_slug(slug: str) -> str:
    words = re.split(r"[-_]+", slug.strip())
    return " ".join(w[:1].upper() + w[1:] if w else w for w in words) or slug


def project_title_for_channel(channel: Optional[str], registry_path: str) -> tuple[str, str]:
    """``(group_id, group_title)`` for a channel id, resolved against the registry. Never raises."""
    if not channel:
        return "other", "Other"
    chan_map = _parse_registry_channel_map(registry_path)
    slug = chan_map.get(channel)
    if not slug:
        return "", ""
    sections = _parse_registry_sections(registry_path)
    section = sections.get(slug.lower())
    title = section["title"] if section else _prettify_slug(slug)
    return slug.lower(), title


# -------------------------------------------------------------------------------- sessions.json

def _load_sessions_index(path: str) -> dict:
    def build(p: str) -> dict:
        try:
            with open(p, encoding="utf-8") as fh:
                data = json.load(fh)
        except (OSError, ValueError):
            return {}
        return data if isinstance(data, dict) else {}

    return _cached_by_mtime("sessions_index", path, build)


def channel_name_fallback(origin_session: str, channel: Optional[str], sessions_json: str) -> str:
    if not channel:
        return ""
    entry = _load_sessions_index(sessions_json).get(origin_session)
    if not isinstance(entry, dict):
        return ""
    origin = entry.get("origin") or {}
    name = origin.get("chat_name") if isinstance(origin, dict) else None
    return name or ""


# ------------------------------------------------------------------------------------- origin

def parse_origin(origin_session: Optional[str]) -> dict:
    """Best-effort split of a session key
    (``agent:<profile>:<platform>:<kind>:<scope>:<channel>:<thread>``). Missing parts are "" —
    never raises, never assumes a platform has every segment (dm/local/photon origins are
    shorter)."""
    parts = (origin_session or "").split(":")
    get = lambda i: parts[i] if len(parts) > i else ""
    return {
        "platform": get(2),
        "kind": get(3),
        "scope": get(4),
        "channel": get(5) if get(3) == "group" else "",
        "thread": get(6) if get(3) == "group" else "",
    }


# -------------------------------------------------------------------------------------- state.db

def _sqlite_ro(path: str):
    return sqlite3.connect(f"file:{path}?mode=ro", uri=True, timeout=5)


def read_delegations(state_db: str, now: float) -> list:
    """Rows from ``async_delegations`` active in the last 24h: running, or finished/failed with
    activity inside the window. Degrades to [] if the db is missing or locked."""
    try:
        con = _sqlite_ro(state_db)
        try:
            rows = con.execute(
                "SELECT delegation_id, origin_session, parent_session_id, state, "
                "dispatched_at, completed_at, updated_at FROM async_delegations"
            ).fetchall()
        finally:
            con.close()
    except sqlite3.Error:
        return []
    out = []
    for did, origin, parent, state, dispatched, completed, updated in rows:
        last = completed or updated or dispatched or 0
        if state == "running" or (last and now - float(last) < ACTIVE_WINDOW_S):
            out.append({
                "delegation_id": did, "origin_session": origin, "parent_session_id": parent,
                "state": state, "dispatched_at": dispatched, "completed_at": completed,
            })
    return out


_PCT_RE = re.compile(r"PROGRESS:\s*~?(\d{1,3})\s*%\s*[\u2014\-:\u2013]*\s*(.*)", re.I)


def pm_progress(state_db: str, session_id: Optional[str]) -> dict:
    """``{"status_line": str, "percent": int|None, "updated_at": float|None}`` for the PM
    (parent) session: the latest ``PROGRESS: NN% — step`` line in its recent assistant messages,
    else its last activity time with no percent. Degrades to an empty dict."""
    if not session_id:
        return {}
    try:
        con = _sqlite_ro(state_db)
        try:
            srow = con.execute(
                "SELECT display_name, last_activity_at FROM sessions WHERE id=?", (session_id,)
            ).fetchone()
            rows = con.execute(
                "SELECT role, content, timestamp FROM messages WHERE session_id=? "
                "ORDER BY id DESC LIMIT 200", (session_id,)
            ).fetchall()
        finally:
            con.close()
    except sqlite3.Error:
        return {}
    pct, step, ts = None, None, None
    for role, content, timestamp in rows:
        if role != "assistant" or not content:
            continue
        m = None
        for m in _PCT_RE.finditer(content):
            pass
        if m:
            pct, step, ts = int(m.group(1)), redact(m.group(2).strip().splitlines()[0])[:160], timestamp
            break
    display_name = srow[0] if srow else None
    last_activity = srow[1] if srow else None
    if pct is not None:
        return {"status_line": step or f"{pct}%", "percent": pct, "updated_at": ts, "title": display_name}
    return {"status_line": "working", "percent": None, "updated_at": last_activity, "title": display_name}


# ------------------------------------------------------------------------------------- manifest

def _read_json(path: str) -> Optional[dict]:
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else None
    except (OSError, ValueError):
        return None


def _tail_text(path: str, max_bytes: int = TAIL_BYTES) -> str:
    """The last ``max_bytes`` of a file, decoded best-effort. Never reads the whole file."""
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as fh:
            if size > max_bytes:
                fh.seek(size - max_bytes)
            data = fh.read()
        return data.decode("utf-8", errors="replace")
    except OSError:
        return ""


_LOG_LINE = re.compile(r"^(\d{2}:\d{2}:\d{2})\s+(\w+)\s*\|\s?(.*)$")


def _parse_log_lines(text: str) -> list:
    """``[(hh_mm_ss, role, rest), ...]`` in file order, from a task-N.log tail. Lines that don't
    match the transcript grammar (truncated first line of the tail) are skipped."""
    out = []
    for line in text.splitlines():
        m = _LOG_LINE.match(line)
        if m:
            out.append((m.group(1), m.group(2), m.group(3)))
    return out


_TOOL_CALL = re.compile(r"^->\s*([\w.]+)\((.*)\)\s*$")
_RESULT_JSON = re.compile(r"\{.*\}\s*$")

_KIND_BY_TOOL = {
    "terminal": "terminal", "mcp__terminal": "terminal",
    "read_file": "read", "mcp__read_file": "read",
    "search_files": "search", "mcp__search_files": "search",
    "patch": "edit", "mcp__patch": "edit", "write_file": "edit", "mcp__write_file": "edit",
    "web_search": "web", "mcp__web_search": "web", "web_extract": "web", "mcp__web_extract": "web",
    "delegate_task": "agent", "mcp__execute_code": "agent",
}
_VERB_BY_KIND = {"terminal": "Run", "read": "Read", "search": "Search", "edit": "Edit",
                 "web": "Web", "agent": "Delegate", "other": "Call"}
_PATH_BASENAME = re.compile(r"(?:[\w.\-]+/)+([\w.\-]+)")


def _short_arg(arg: str, limit: int = 60) -> str:
    arg = redact(arg)
    arg = re.sub(r"\s+", " ", arg).strip()
    arg = _PATH_BASENAME.sub(r"\1", arg)  # "a/b/HuddleStore.swift" -> "HuddleStore.swift"
    return arg if len(arg) <= limit else arg[: limit - 1] + "\u2026"


def build_steps(lines: list) -> list:
    """The last ``MAX_STEPS`` tool-call lines as readable ``HuddleStep`` dicts, oldest first."""
    tool_lines = [(ts, rest) for ts, role, rest in lines if role == "tool"]
    tool_lines = tool_lines[-MAX_STEPS:]
    steps = []
    for i, (ts, rest) in enumerate(tool_lines):
        m = _TOOL_CALL.match(rest.strip())
        tool_name = m.group(1) if m else rest.strip().split("(")[0] or "tool"
        arg = m.group(2) if m else ""
        kind = _KIND_BY_TOOL.get(tool_name, "other")
        label = f"{_VERB_BY_KIND.get(kind, 'Call')} {_short_arg(arg)}".strip()
        steps.append({"id": f"step-{i}", "kind": kind, "label": redact(label)[:160], "state": "done"})
    if steps:
        steps[-1]["state"] = "running"
    return steps


def build_terminal(lines: list) -> Optional[dict]:
    """The last terminal tool call + its paired result line (next line, if it is one), capped at
    ``MAX_TERMINAL_OUTPUT`` post-redaction."""
    last_cmd = None
    last_idx = None
    for i, (ts, role, rest) in enumerate(lines):
        if role != "tool":
            continue
        m = _TOOL_CALL.match(rest.strip())
        if m and m.group(1) in ("terminal", "mcp__terminal"):
            last_cmd, last_idx = m.group(2), i
    if last_cmd is None:
        return None
    output = ""
    if last_idx is not None and last_idx + 1 < len(lines):
        _, role, rest = lines[last_idx + 1]
        if role == "result":
            m = _RESULT_JSON.search(rest)
            if m:
                try:
                    payload = json.loads(m.group(0))
                    output = str(payload.get("output") or "")
                except (ValueError, TypeError):
                    output = rest
            else:
                output = rest
    command = redact(last_cmd)[:300]
    output = redact(output)
    if len(output) > MAX_TERMINAL_OUTPUT:
        output = output[:MAX_TERMINAL_OUTPUT]
    return {"command": command, "output": output}


def build_progress(lines: list) -> Optional[dict]:
    for ts, role, rest in reversed(lines):
        if role not in ("think", "assistant"):
            continue
        m = None
        for m in _PCT_RE.finditer(rest):
            pass
        if m:
            label = redact(m.group(2).strip().splitlines()[0])[:120] or None
            return {"completed": None, "total": None, "label": label, "percent": int(m.group(1))}
    return None


def _epoch_from_hms(base_date, hms: str):
    import datetime
    h, mnt, s = (int(x) for x in hms.split(":"))
    return datetime.datetime.combine(base_date, datetime.time(h, mnt, s), tzinfo=datetime.timezone.utc)


def compute_timestamps(started_str: Optional[str], lines: list, now: float):
    """``(working_since, updated_at)`` epoch seconds, handling midnight rollover: log lines carry
    only HH:MM:SS, so a time that goes backwards versus the previous line means the day rolled
    over (the box runs UTC, per the brief)."""
    import datetime
    try:
        start_dt = datetime.datetime.strptime(started_str, "%Y-%m-%d %H:%M:%S").replace(
            tzinfo=datetime.timezone.utc)
    except (ValueError, TypeError):
        return now, now
    working_since = start_dt.timestamp()
    cur_date = start_dt.date()
    prev_hms = start_dt.strftime("%H:%M:%S")
    updated_at = working_since
    for hms, role, rest in lines:
        if hms < prev_hms:
            cur_date += datetime.timedelta(days=1)
        prev_hms = hms
        updated_at = _epoch_from_hms(cur_date, hms).timestamp()
    return working_since, updated_at


def task_role(goal: Optional[str]) -> str:
    head = (goal or "")[:200].lower()
    if re.search(r"\breview\b", head) or re.search(r"\bqa\b", head):
        return "reviewer"
    return "developer"


_LANE_PATTERN = re.compile(r"lane\s+`([^`]+)`")
_SENDER_RE = re.compile(r"^\[[^\]]*\]\s*")


def task_title(goal: Optional[str]) -> str:
    g = goal or ""
    m = _LANE_PATTERN.search(g)
    if m:
        return m.group(1)
    g = re.sub(r"\s+", " ", g).strip()
    g = _SENDER_RE.sub("", g)
    g = _PATH_BASENAME.sub(r"\1", g)
    g = re.split(r"(?<=[.;:?])\s", g)[0]
    return g if len(g) <= 70 else g[:67] + "\u2026"


def task_state(status: Optional[str], updated_at: Optional[float], now: float) -> str:
    if status == "completed":
        return "done"
    if status in ("error", "timeout", "interrupted"):
        return "failed"
    if status == "running":
        if updated_at is not None and now - updated_at >= STALE_WORKING_S:
            return "idle"       # "not shown as working" — degrades rather than guessing failed
        return "working"
    return "idle"


def slack_link(channel: Optional[str], thread: Optional[str]) -> Optional[str]:
    """``https://slack.com/app_redirect?channel=<id>&message_ts=<ts>`` — the form Slack documents
    for jumping to a channel; UNTESTED against a real client (docs/design/feed-contract.md says
    to call this out)."""
    if not channel or not thread:
        return None
    return f"https://slack.com/app_redirect?channel={channel}&message_ts={thread}"


# --------------------------------------------------------------------------------------- build

def build_agent_from_task(delegation_id: str, idx: int, task: dict, group_id: str,
                           started_str: Optional[str], delegation_root: str, now: float) -> dict:
    log_path = task.get("log") or ""
    lines = _parse_log_lines(_tail_text(log_path))
    working_since, updated_at = compute_timestamps(started_str, lines, now)
    status = task.get("status")
    state = task_state(status, updated_at, now)
    progress = build_progress(lines)
    return {
        "id": f"{delegation_id}-{idx}",
        "group_id": group_id,
        "role": task_role(task.get("goal")),
        "title": task_title(task.get("goal")),
        "status_line": (progress or {}).get("label") or status or "working",
        "state": state,
        "progress": progress,
        "steps": build_steps(lines),
        "terminal": build_terminal(lines),
        "slack_url": None,
        "requests": [],   # see Server/huddle/README.md: no supported cross-process read exists
        "updated_at": updated_at,
        "working_since": working_since if state == "working" else None,
    }


def build_feed(roots: Optional[dict] = None, now: Optional[float] = None) -> dict:
    """``HuddleFeed`` (docs/design/feed-contract.md), built from real files/DB rows. Never
    raises: any source that is missing, locked or malformed degrades to "skip this entry", never
    a 500."""
    roots = {**DEFAULT_ROOTS, **(roots or {})}
    now = now if now is not None else time.time()

    groups: dict[str, dict] = {}
    group_pm_candidate: dict[str, tuple] = {}   # group_id -> (dispatched_at, parent_session_id)

    for deleg in read_delegations(roots["state_db"], now):
        origin = parse_origin(deleg["origin_session"])
        channel = origin["channel"]
        group_id, group_title = project_title_for_channel(channel, roots["registry_path"])
        if not group_id:
            name = channel_name_fallback(deleg["origin_session"], channel, roots["sessions_json"])
            if name:
                group_id, group_title = channel or "other", name
            elif channel:
                group_id, group_title = channel, channel
            else:
                group_id, group_title = "other", "Other"

        manifest_path = os.path.join(roots["delegation_root"], deleg["delegation_id"], "manifest.json")
        manifest = _read_json(manifest_path)
        if manifest is None:
            continue
        started_str = manifest.get("started")

        grp = groups.setdefault(group_id, {
            "id": group_id, "title": group_title,
            "slack_url": slack_link(channel, origin["thread"]),
            "agents": [],
        })

        best = group_pm_candidate.get(group_id)
        if best is None or (deleg.get("dispatched_at") or 0) > best[0]:
            group_pm_candidate[group_id] = (deleg.get("dispatched_at") or 0, deleg.get("parent_session_id"))

        for task in manifest.get("tasks", []):
            try:
                agent = build_agent_from_task(
                    deleg["delegation_id"], task.get("index", 0), task, group_id,
                    started_str, roots["delegation_root"], now)
            except Exception:
                continue   # one malformed task never takes down the whole feed
            if agent["state"] == "done" and now - agent["updated_at"] > ACTIVE_WINDOW_S:
                continue
            grp["agents"].append(agent)

    for group_id, (_, parent_session_id) in group_pm_candidate.items():
        if not parent_session_id:
            continue
        info = pm_progress(roots["state_db"], parent_session_id)
        if not info:
            continue
        grp = groups[group_id]
        grp["agents"].insert(0, {
            "id": f"pm-{parent_session_id}",
            "group_id": group_id,
            "role": "pm",
            "title": info.get("title") or "PM",
            "status_line": info.get("status_line") or "working",
            "state": "working" if info.get("percent") is not None else "idle",
            "progress": ({"completed": None, "total": None, "label": None,
                          "percent": info["percent"]} if info.get("percent") is not None else None),
            "steps": [],
            "terminal": None,
            "slack_url": grp["slack_url"],
            "requests": [],
            "updated_at": info.get("updated_at") or now,
            "working_since": None,
        })

    return {
        "version": 1,
        "generated_at": now,
        "groups": [g for g in groups.values() if g["agents"]],
    }
