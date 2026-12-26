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
import shlex
import sqlite3
import sys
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
MAX_STEPS = 12

# ------------------------------------------------------------------------------------ redaction
#
# Round 2 (brief item 1, hard gate): redact through Hermes' OWN redactor
# (`/opt/hermes/agent/redact.py::redact_sensitive_text`, the same function
# `agent.redact_approval_display._redact_approval_command` calls with `force=True`) rather than
# trusting a second, smaller pattern set to independently catch everything it already covers —
# escaped JSON-in-JSON, `Pwd=...;` connection strings, vendor-prefixed tokens (`ghs_`, Google
# `AIza...`, Stripe `sk_live_...`), `Authorization: Basic ...` headers, private-key blocks. It is
# a normal import (this plugin runs inside the dashboard process, which already has /opt/hermes
# importable); `_load_hermes_redactor` additionally inserts /opt/hermes onto `sys.path` so the
# SAME import still works from a standalone test runner off that process (read-only — the module
# itself is pure, dependency-free Python, proven by `bash Tools/test-server.sh` actually
# exercising the real module, not a fixture).
#
# Two things Hermes' redactor does NOT do, which this module adds on top (per the brief, "plus
# your own patterns"):
#   - `curl -u user:pass` / `--user user:pass` (its CLI-flag pass has no entry for curl's `-u`).
#   - An unterminated private-key block: a tail read can cut a log file's own BEGIN...END block
#     before the END line ever arrives. Hermes' pattern requires both ends to match; dropping the
#     whole thing from the BEGIN marker onward (never guessing where the real END would have
#     been) happens BEFORE the Hermes pass runs.
#
# Fail CLOSED when the real redactor is not importable anywhere (brief item 1): this module's own
# smaller pattern set below is kept only as that fallback's best-effort layer for free text
# (goal/title/status lines); `build_terminal`/`build_steps` go further and return no terminal
# output and no step arguments at all in that case (`redactor_available()`), because arbitrary
# tool OUTPUT is exactly the surface this module's own patterns are not proven to fully cover.


def _load_hermes_redactor():
    try:
        from agent.redact import redact_sensitive_text
        return redact_sensitive_text
    except ImportError:
        pass
    hermes_root = "/opt/hermes"
    if hermes_root not in sys.path and os.path.isdir(hermes_root):
        sys.path.insert(0, hermes_root)
        try:
            from agent.redact import redact_sensitive_text
            return redact_sensitive_text
        except ImportError:
            return None
    return None


_HERMES_REDACT = _load_hermes_redactor()


def redactor_available() -> bool:
    """Whether the real Hermes redactor loaded. False only degrades `build_terminal`/`build_steps`
    (fail closed); `redact()` itself still applies this module's own fallback patterns."""
    return _HERMES_REDACT is not None


# This module's own patterns — applied ALWAYS (hard gate: "plus your own patterns"), fully
# stripping each KNOWN vendor-prefixed/opaque token shape BEFORE Hermes' own pass ever runs.
# Hermes' own equivalent is a PARTIAL reveal for these ("ghp_ab...klmn" — the public "ghp_"
# prefix plus 2 head + 4 tail characters of the actual secret body); the hard gate here treats
# any secret-body character beyond the fixed public prefix as a leak, so these run first and
# replace the WHOLE match (including the prefix) with a flat marker — nothing of the real body
# is ever handed to Hermes' own, weaker reveal for these specific shapes.
#
# Round 3: minimum body lengths dropped low (4+, was 10-30+) so a CUT-OFF prefix (a log tail that
# stops mid-token) still gets fully redacted, not just a full-length one — these prefixes do not
# occur in ordinary prose, so a short match is still worth it; `\b` keeps a prefix like "sk-" from
# firing inside an unrelated word (checked directly: "disk-image" has no word boundary before its
# own "sk-", since both neighbouring characters are word characters).
_SECRET_PATTERNS = [
    re.compile(r"\bghp_[A-Za-z0-9]{4,}\b"),
    re.compile(r"\bgithub_pat_[A-Za-z0-9_]{4,}\b"),
    re.compile(r"\bgh[osur]_[A-Za-z0-9]{4,}\b"),
    re.compile(r"\bgitlab_[A-Za-z0-9_-]{4,}\b"),
    re.compile(r"\bglpat-[A-Za-z0-9_-]{4,}\b"),
    re.compile(r"\bsk-proj-[A-Za-z0-9_-]{4,}\b"),
    re.compile(r"\bsk_live_[A-Za-z0-9]{4,}\b"),
    re.compile(r"\brk_live_[A-Za-z0-9]{4,}\b"),
    re.compile(r"\bsk-[A-Za-z0-9_-]{4,}\b"),
    re.compile(r"\bxox[a-eprs]-[A-Za-z0-9-]{4,}\b"),
    re.compile(r"\bxapp-[A-Za-z0-9-]{4,}\b"),
    re.compile(r"\bnpm_[A-Za-z0-9]{4,}\b"),
    re.compile(r"\bhf_[A-Za-z0-9]{4,}\b"),
    re.compile(r"\bAKIA[0-9A-Z]{4,}\b"),                        # AWS access key id
    re.compile(r"\bAIza[A-Za-z0-9_-]{4,}\b"),                   # Google API key
    re.compile(r"\bSG\.[A-Za-z0-9_-]{4,}\b"),                   # SendGrid
    re.compile(r"\bdop_v1_[A-Za-z0-9]{4,}\b"),                  # DigitalOcean
    re.compile(r"\bshpat_[A-Za-z0-9]{4,}\b"),                   # Shopify
    re.compile(r"\bya29\.[A-Za-z0-9_-]{4,}\b"),                 # Google OAuth access token
    re.compile(r"\baws_secret_access_key\s*[=:]\s*\S+", re.I),
    re.compile(r"\bey[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b"),  # JWT
    re.compile(r"\bBearer\s+\S+", re.I),
    re.compile(r"\bBasic\s+\S+", re.I),
    re.compile(r"(?i)\bPwd\s*=\s*[^;]+", 0),                  # "Pwd=...;" connection strings
    re.compile(r"\b[a-zA-Z][a-zA-Z0-9+.-]*://[^\s/:@]+:[^\s/:@]+@\S+"),  # URL with credentials
]
# "curl -u user:pass" / "curl --user user:pass" / glued "curl -uuser:pass" (no space at all) —
# Hermes' own CLI-flag redaction has no entry for curl's/wget's basic-auth flags (checked
# directly, see handoff.md); this module's own pattern instead. `-u\s*` (zero-or-more) is
# deliberate: `-uadmin:secret` (glued, no space before the username) is a real shape attack.py
# proved leaks with `-u\s+` (one-or-more).
_CURL_BASIC_AUTH = re.compile(
    r"(--user[= ]|-u\s*)([\"']?)([^\s\"':]+):([^\s\"']+)\2",
)

_PRIVATE_KEY_OPEN = re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")
_PRIVATE_KEY_CLOSE = re.compile(r"-----END [A-Z0-9 ]*PRIVATE KEY-----")
# Used only as the fallback pattern set's own private-key pass (whole, terminated blocks); the
# unterminated case is handled separately by `_drop_unterminated_private_key_blocks` below.
_PRIVATE_KEY_BLOCK = re.compile(
    r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?-----END [A-Z0-9 ]*PRIVATE KEY-----",
    re.S,
)


def _drop_unterminated_private_key_blocks(text: str) -> str:
    """A BEGIN...PRIVATE KEY marker with no matching END anywhere after it in this text is a block
    a log tail (or the log writer's own size cap) cut mid-body (brief item 2): never guess where
    the real END would have landed — drop everything from the opener to the end of the text."""
    m = _PRIVATE_KEY_OPEN.search(text)
    if m is None:
        return text
    if _PRIVATE_KEY_CLOSE.search(text, m.end()) is not None:
        return text  # a complete block exists past this opener; leave it to the normal pass
    return text[: m.start()] + "[redacted-private-key-truncated]"


def _mask_curl_basic_auth(m: "re.Match[str]") -> str:
    return f"{m.group(1)}{m.group(2)}{m.group(3)}:***{m.group(2)}"


# Bare "key=value" / "key: value" assignments whose NAME contains key/token/secret/pass/pwd/
# credential — "pass" alone subsumes password/passwd/passphrase/anypass as a word or name part
# (brief round 3 item 1's own phrasing), matched ANYWHERE in the text (not just at a line start or
# after a joining "_" — Hermes' own lowercase env-assignment pass requires one of those two
# shapes, so "db password=x connect" sitting mid-sentence slips past it; checked directly against
# the real import, see handoff.md). Applied ALWAYS, on top of Hermes' own pass, never only as a
# fallback.
_BARE_KV_SECRET = re.compile(
    r"\b([A-Za-z0-9_-]*(?:key|token|secret|pass|pwd|credential)[A-Za-z0-9_-]*)"
    r"\s*[:=]\s*(\"[^\"]*\"|'[^']*'|\S+)",
    re.I,
)
# "scheme://user:pass@host" credentials in a URL — likewise applied always, not only as fallback.
_URL_CREDENTIALS = re.compile(r"\b([a-zA-Z][a-zA-Z0-9+.-]*://)([^\s/:@]+):([^\s/:@]+)@")

# A JSON (or escaped-JSON-in-JSON — logs hold JSON inside JSON) key:value pair whose key contains
# key/token/secret/pass/pwd/credential/code (an OAuth authorization `code`/PKCE `code_verifier`),
# e.g. {"password": "..."} or \"api_key\": \"...\" — one of the brief's explicit hard-gate cases.
# Applied ALWAYS and FIRST, independent of whether the real Hermes redactor is importable at all:
# this is too basic/universal a shape to leave to a single dependency, even though Hermes' own
# JSON-field pass (when available) also covers it.
_JSON_KV_SECRET = re.compile(
    r'(\\?"[A-Za-z0-9_-]*(?:key|token|secret|pass|pwd|credential|code)[A-Za-z0-9_-]*\\?"'
    r'\s*:\s*)\\?"([^"\\]*(?:\\.[^"\\]*)*)\\?"',
    re.I,
)

# Round 3 item 2 — shapes attack.py proved leaked, applied ALWAYS, each keeping its own
# surrounding command/text readable and masking only the secret portion.
_SSHPASS_RE = re.compile(r"(\bsshpass\s+-p\s+)([\"']?)(\S+?)\2(?=\s|$)")
_DB_DASH_P_RE = re.compile(r"\b(mysql|mysqldump|psql)\b([^\n]{0,80}?)(?<!-)-p(\S+)")
_LFTP_RE = re.compile(r"(\blftp\s+-u\s+[^,\s]+,)(\S+)")
_HTPASSWD_RE = re.compile(r"(\bhtpasswd\b.*\s)(\S+)\s*$", re.M)
_SAS_SIG_RE = re.compile(r"([?&]sig=)([^&\s]+)")
_SLACK_WEBHOOK_RE = re.compile(r"https://hooks\.slack\.com/services/\S+")
# "the password is X" / "my passphrase is X" — a sensitive word followed by "is VALUE", no `:`/`=`
# separator at all (so `_BARE_KV_SECRET` never sees it).
_SENSITIVE_IS_RE = re.compile(r"\b(password|passphrase|secret|token|pwd|credential)(\s+is\s+)(\S+)", re.I)
# <password>X</password> — an XML element whose tag names a sensitive word.
_XML_SENSITIVE_RE = re.compile(
    r"(<(\w*(?:key|token|secret|pass|pwd|credential)\w*)>)([^<]*)(</\2>)", re.I)


# "--password VALUE" / "--password 'VALUE'" — a space-separated long CLI flag (not `--flag=value`,
# already covered by `_BARE_KV_SECRET`'s `[:=]` separator) whose own value can be a QUOTED span
# containing a space; matched and masked BEFORE Hermes gets a chance to run its OWN env-assignment
# pass on it (Hermes stops at the first whitespace, partially masking a quoted multi-word value —
# checked directly, see handoff.md).
_CLI_FLAG_SECRET_RE = re.compile(
    r"(--[\w-]*(?:key|token|secret|pass|pwd|credential)[\w-]*[= ])(\"[^\"]*\"|'[^']*'|\S+)",
    re.I,
)


def _mask_cli_flag_secret(m: "re.Match[str]") -> str:
    value = m.group(2)
    if value in ("***", '"***"', "'***'") or "[redacted" in value:
        return m.group(0)
    return f"{m.group(1)}[redacted]"


def _mask_sshpass(m: "re.Match[str]") -> str:
    return f"{m.group(1)}{m.group(2)}[redacted]{m.group(2)}"


def _mask_db_dash_p(m: "re.Match[str]") -> str:
    return f"{m.group(1)}{m.group(2)}-p[redacted]"


def _mask_lftp(m: "re.Match[str]") -> str:
    return f"{m.group(1)}[redacted]"


def _mask_htpasswd(m: "re.Match[str]") -> str:
    return f"{m.group(1)}[redacted]"


def _mask_sensitive_is(m: "re.Match[str]") -> str:
    return f"{m.group(1)}{m.group(2)}[redacted]"


def _mask_xml_sensitive(m: "re.Match[str]") -> str:
    return f"{m.group(1)}[redacted]{m.group(4)}"


def _mask_bare_kv_secret(m: "re.Match[str]") -> str:
    value = m.group(2)
    if value in ("***", '"***"', "'***'") or "[redacted" in value:
        return m.group(0)  # already redacted by an earlier pass; leave it alone
    return f"{m.group(1)}=[redacted]"


def _mask_json_kv_secret(m: "re.Match[str]") -> str:
    if "[redacted" in m.group(2) or m.group(2) == "***":
        return m.group(0)
    prefix = m.group(1)
    quote = '\\"' if prefix.rstrip().endswith('\\"') else '"'
    return f"{prefix}{quote}[redacted]{quote}"


def redact(text: Optional[str], replacement: str = "[redacted]") -> str:
    """Redact BEFORE any truncation ever happens — a secret split across a later cut is still a
    secret. Never raises; a non-string input becomes ``""``.
    Brief round 4 item 4: free text (goal/title, status line, progress label, session title —
    never terminal/step content, which items 1-3 above already withhold by allowlist) that holds
    an opaque run, a known vendor prefix, or a password-taking tool WITH ARGUMENTS replaces the
    WHOLE text with ``replacement`` (the caller's own role or state word, defaulting to
    "[redacted]" for a bare call) — not the usual partial, pattern-by-pattern masking below, which
    cannot enumerate every shape (PM's own 2nd attack found 49/67 new shapes still leaking through
    it). An ordinary sentence with none of these three shapes is untouched by this check and
    still goes through the patterns below exactly as before."""
    if not isinstance(text, str) or not text:
        return ""
    if _free_text_should_wipe(text):
        return replacement
    out = _drop_unterminated_private_key_blocks(text)
    out = _CURL_BASIC_AUTH.sub(_mask_curl_basic_auth, out)
    out = _JSON_KV_SECRET.sub(_mask_json_kv_secret, out)
    out = _PRIVATE_KEY_BLOCK.sub("[redacted-private-key]", out)
    out = _SSHPASS_RE.sub(_mask_sshpass, out)
    out = _DB_DASH_P_RE.sub(_mask_db_dash_p, out)
    out = _LFTP_RE.sub(_mask_lftp, out)
    out = _HTPASSWD_RE.sub(_mask_htpasswd, out)
    out = _SAS_SIG_RE.sub(r"\1[redacted]", out)
    out = _SLACK_WEBHOOK_RE.sub("[redacted-slack-webhook]", out)
    out = _XML_SENSITIVE_RE.sub(_mask_xml_sensitive, out)
    # These two run BEFORE Hermes on purpose: Hermes' own env-assignment pass stops at the first
    # whitespace, so a QUOTED value that itself contains a space ("password=\"P@ss w0rd!\"")
    # comes back only partially masked if Hermes sees it first (checked directly) — matching the
    # whole quoted span ourselves first means Hermes never gets a chance to mangle it.
    out = _CLI_FLAG_SECRET_RE.sub(_mask_cli_flag_secret, out)
    out = _BARE_KV_SECRET.sub(_mask_bare_kv_secret, out)
    for pat in _SECRET_PATTERNS:
        out = pat.sub("[redacted]", out)
    if _HERMES_REDACT is not None:
        # Fixed-point, not a single pass: on real data a second call can still find something a
        # first call did not (observed directly against this box's own live feed — never assumed
        # idempotent). Looping to a fixed point is what actually satisfies the brief's own "Done"
        # bar ("running it over the complete JSON must change nothing"), whatever the cause.
        for _ in range(4):
            next_out = _HERMES_REDACT(out, force=True)
            if next_out == out:
                break
            out = next_out
        else:
            out = next_out
    # Applied unconditionally (brief: "plus your own patterns"), catching what Hermes' own pass
    # does not: a bare "key=value"/"password=value" mid-sentence, and URL-embedded credentials
    # that survived the coarser whole-URL pattern above (e.g. a scheme this module doesn't know).
    # Run again here (idempotent — both mask functions skip an already-redacted value) in case
    # Hermes' own pass exposed a new bare assignment it did not fully finish masking itself.
    out = _CLI_FLAG_SECRET_RE.sub(_mask_cli_flag_secret, out)
    out = _BARE_KV_SECRET.sub(_mask_bare_kv_secret, out)
    out = _URL_CREDENTIALS.sub(r"\1\2:***@", out)
    out = _SENSITIVE_IS_RE.sub(_mask_sensitive_is, out)
    return out


# Any of these words/phrases, in any case, anywhere in the line (also as part of a longer name,
# e.g. "DB_PASSWORD", "FTP_STAGING_PASS", "AccountKey") — brief item 1's own list verbatim, "pass"
# alone subsumes password/passwd/passphrase/anypass as a word or name part.
_SENSITIVE_WORD_RE = re.compile(
    r"pass|pwd|secret|token|credential|api\s*key|access\s*key|private\s*key|"
    r"\bauth\b|\bauthorization\b|cookie|bearer|signature|sig=|code_verifier|"
    r"webhook|hooks\.slack\.com",
    re.I,
)

# A tool invocation whose own CLI takes a password as a plain argument (brief item 1's list).
# curl/wget are flag-based (the glued/spaced `-u`/`--user` form itself is the signal, not the
# tool name, since many other tools also take `-u` for something harmless).
_PASSWORD_TOOL_RE = re.compile(
    r"\b(sshpass|htpasswd|lftp|mysql|mysqldump|psql|openssl|ftp)\b|\bdocker\s+login\b|"
    r"\bsecurity\s+(?:add|find)-\S*password\b|"
    r"\b(?:curl|wget)\b[^\n]*(?:-u\s*|--user[= ])|(?:^|\s)-u(?=[A-Za-z0-9])",
    re.I,
)

# A known vendor prefix, even cut off mid-token (brief item 1): a short minimum body length on
# purpose — these prefixes essentially never occur in ordinary prose, so a few characters past
# the prefix is still worth hiding the whole line for, truncated log tail or not.
_VENDOR_PREFIX_CUT_RE = re.compile(
    r"\b(?:ghp_|ghs_|gho_|ghu_|ghr_|github_pat_|gitlab_|glpat-|sk-proj-|sk_live_|rk_live_|sk-|"
    r"xox[a-eprs]-|xapp-|npm_|hf_|AIza|AKIA|SG\.|dop_v1_|shpat_|ya29\.)[A-Za-z0-9_-]{3,}",
)

_HEX40_RE = re.compile(r"^[0-9a-f]{40}$", re.I)
_UUID_RE = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", re.I)
_OPAQUE_CANDIDATE_RE = re.compile(r"[A-Za-z0-9+/_=-]{20,}")


def _is_opaque_secret_shape(run: str) -> bool:
    """Brief item 1: an opaque run of 20+ chars from ``[A-Za-z0-9+/_=-]`` that mixes letters and
    digits — ALLOWED: plain 40-char hex (a git SHA), a UUID, and a path/file name whose own parts
    (split on ``/``) are each under 20 characters."""
    if _HEX40_RE.match(run) or _UUID_RE.match(run):
        return False
    if "/" in run and all(len(part) < 20 for part in run.split("/")):
        return False
    has_alpha = any(c.isalpha() for c in run)
    has_digit = any(c.isdigit() for c in run)
    return has_alpha and has_digit


def _line_has_opaque_secret_shape(line: str) -> bool:
    return any(_is_opaque_secret_shape(m.group(0)) for m in _OPAQUE_CANDIDATE_RE.finditer(line))


def _line_could_hold_secret(line: str) -> bool:
    """Whether a candidate string (e.g. a step's extracted file base name) could itself hold a
    secret. Never raises; ``""``/``None`` is safe."""
    if not line:
        return False
    if redact(line) != line:
        return True
    if _SENSITIVE_WORD_RE.search(line):
        return True
    if _PASSWORD_TOOL_RE.search(line):
        return True
    if _VENDOR_PREFIX_CUT_RE.search(line):
        return True
    if _line_has_opaque_secret_shape(line):
        return True
    return False


def _free_text_should_wipe(text: str) -> bool:
    """Brief round 4 item 4's own three triggers for a WHOLE free-text replacement (as opposed to
    the partial, per-pattern masking `redact()` otherwise does): an opaque run, a known vendor
    prefix, or a password-taking tool WITH ARGUMENTS — "with arguments" is enforced by requiring
    some non-whitespace text after the match (a bare tool NAME alone, as in an ordinary sentence
    mentioning it, does not trigger this)."""
    if _line_has_opaque_secret_shape(text):
        return True
    if _VENDOR_PREFIX_CUT_RE.search(text):
        return True
    m = _PASSWORD_TOOL_RE.search(text)
    if m and text[m.end():].strip():
        return True
    return False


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
    stopping at the first header). Degrades to {} on any read error.
    Brief item 6: a "no project" channel's own entry is sometimes just ``#channel-name`` (real
    data — `C0BRV7C41R9 \u2192 #brainstorming (executive, no project)`); the leading "#" is
    stripped here, at the source, so neither the group id nor its prettified title ever carries
    one."""

    def build(p: str) -> dict:
        out: dict[str, str] = {}
        try:
            with open(p, encoding="utf-8") as fh:
                for line in fh:
                    m = _CHANNEL_LINE.match(line.strip())
                    if m:
                        out[m.group(1)] = m.group(2).rstrip(".,;").lstrip("#")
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


_SLUG_LIKE_RE = re.compile(r"^[a-z0-9]+(?:[-_][a-z0-9]+)*$")


def project_title_for_channel(channel: Optional[str], registry_path: str) -> tuple[str, str]:
    """``(group_id, group_title)`` for a channel id, resolved against the registry. Never raises.
    Brief item 6: a registry ``## `` header is sometimes itself just the lowercase slug (never
    given a nicer display name) — that case is prettified too, not used verbatim as a title."""
    if not channel:
        return "other", "Other"
    chan_map = _parse_registry_channel_map(registry_path)
    slug = chan_map.get(channel)
    if not slug:
        return "", ""
    sections = _parse_registry_sections(registry_path)
    section = sections.get(slug.lower())
    if section:
        raw_title = section["title"]
        title = _prettify_slug(raw_title) if _SLUG_LIKE_RE.match(raw_title) else raw_title
    else:
        title = _prettify_slug(slug)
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
    """Brief item 6: a Slack chat name is sometimes stored with its own leading "#" (real data);
    stripped here so it never shows up doubled or bare in a group title."""
    if not channel:
        return ""
    entry = _load_sessions_index(sessions_json).get(origin_session)
    if not isinstance(entry, dict):
        return ""
    origin = entry.get("origin") or {}
    name = origin.get("chat_name") if isinstance(origin, dict) else None
    return (name or "").lstrip("#")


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
    """``{"status_line": str, "percent": int|None, "updated_at": float|None, "last_activity_at":
    float|None, "latest_user_message_at": float|None, "source": str|None}`` for the PM (parent)
    session: the latest ``PROGRESS: NN% — step`` line in its recent assistant messages, else its
    last activity time with no percent. ``last_activity_at``/``source`` back the round-2 state/
    session_id rules; ``latest_user_message_at`` (round 3 item 4) is the session's own latest
    ``user``-role message timestamp — the start of the CURRENT turn, read even when no PROGRESS
    line exists. Degrades to an empty dict."""
    if not session_id:
        return {}
    try:
        con = _sqlite_ro(state_db)
        try:
            srow = con.execute(
                "SELECT display_name, last_activity_at, source FROM sessions WHERE id=?", (session_id,)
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
    latest_user_message_at = None
    for role, content, timestamp in rows:
        if latest_user_message_at is None and role == "user":
            latest_user_message_at = timestamp   # rows are DESC: the first "user" row is the latest
        if role != "assistant" or not content:
            continue
        m = None
        for m in _PCT_RE.finditer(content):
            pass
        if m:
            pct, step, ts = int(m.group(1)), redact(m.group(2).strip().splitlines()[0], "working")[:160], timestamp
            break
    display_name = srow[0] if srow else None
    last_activity = srow[1] if srow else None
    source = srow[2] if (srow is not None and len(srow) > 2) else None
    if pct is not None:
        return {"status_line": step or f"{pct}%", "percent": pct, "updated_at": ts,
                "last_activity_at": last_activity, "latest_user_message_at": latest_user_message_at,
                "source": source, "title": redact(display_name, "PM") or None}
    return {"status_line": "working", "percent": None, "updated_at": last_activity,
            "last_activity_at": last_activity, "latest_user_message_at": latest_user_message_at,
            "source": source, "title": redact(display_name, "PM") or None}


# ------------------------------------------------------------------------------------- manifest

def _read_json(path: str) -> Optional[dict]:
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else None
    except (OSError, ValueError):
        return None


def _tail_text(path: str, max_bytes: int = TAIL_BYTES) -> str:
    """The last ``max_bytes`` of a file, decoded best-effort. Never reads the whole file. When the
    read starts mid-file (the log is bigger than the cap), the FIRST line is dropped outright: a
    tail read can start in the middle of a secret (brief item 2), and there is no way to tell a
    genuinely truncated first line from one that merely started mid-secret, so both degrade the
    same way — drop it, never guess."""
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as fh:
            truncated = size > max_bytes
            if truncated:
                fh.seek(size - max_bytes)
            data = fh.read()
        text = data.decode("utf-8", errors="replace")
        if truncated:
            nl = text.find("\n")
            text = text[nl + 1:] if nl != -1 else ""
        return text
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
    "delegate_task": "agent",
    "execute_code": "script", "mcp__execute_code": "script",   # brief round 6 item 2
    "vision_analyze": "vision", "mcp__vision_analyze": "vision",
}
_PATH_BASENAME = re.compile(r"(?:[\w.\-]+/)+([\w.\-]+)")


# ------------------------------------------------- round 5: constant labels, not copied text
#
# PM's 3rd attack (attack3.py) found secrets still passing as ARGUMENTS of an allowed command
# (18/38) and in the output of allowed tools — the allowlist still COPIED the command/output text
# through once a gate passed, and any gate built from rules (not a fixed enumeration) eventually
# has a shape nobody thought to exclude. The rule this round: the feed no longer copies ANY
# character of a command or its output. `command_label` recognizes a known command SHAPE and
# returns ONLY a constant string from this table — never a slice of the input, "recognized" or
# not. Splitting a command into pieces only has to be good enough to land on the right table
# entry (not a real shell parser, per the user's own correction): split on every shell operator
# this round's attack found (&&, &, ||, |, |&, ;, a newline real or literal `\n`, `\r`, and a `#`
# comment — splitting on any of these, even over-eagerly, is always SAFE, since an unrecognized
# piece is simply skipped, never examined further), then try each piece in order against the
# table; the first piece that matches wins. A piece that matches nothing (a leading `cd`, a
# secret standing in for a program name, a path-disguised program, an env assignment, …) is
# silently skipped — its own content is never looked at beyond "does it match a known shape".

_LABEL_SPLIT_RE = re.compile(r"[&|;#\r]|\\n|\n")   # over-eager splitting is always safe here

_GIT_SUBCOMMANDS = ("status", "add", "commit", "push", "pull", "fetch", "log", "branch",
                     "checkout", "switch", "merge", "rebase", "worktree", "rev-parse",
                     "diff", "show")
_HARNESS_SUBCOMMANDS = ("verify", "merge", "test")
_BASH_SCRIPTS = ("Tools/test.sh", "Tools/test-server.sh", "Tools/run-app.sh")

# (pattern, build(match) -> constant label). Order matters only where one pattern is a prefix of
# another (the more specific "npm run build/test" must be tried before the bare "npm test/ci/
# install", else "npm run build" would never reach the more specific rule — not actually
# ambiguous here since the SECOND token differs ("run" vs "test"/"ci"/"install"), but kept in
# this order for clarity).
_LABEL_TABLE = [
    (re.compile(r"^git\s+(" + "|".join(_GIT_SUBCOMMANDS) + r")\b"), lambda m: f"git {m.group(1)}"),
    (re.compile(r"^swift\s+(build|test)\b"), lambda m: f"swift {m.group(1)}"),
    (re.compile(r"^swiftc\b"), lambda m: "swiftc"),
    (re.compile(r"^xcodebuild\s+(build|test)\b"), lambda m: f"xcodebuild {m.group(1)}"),
    (re.compile(r"^dotnet\s+(build|test|restore|publish)\b"), lambda m: f"dotnet {m.group(1)}"),
    (re.compile(r"^(npm|pnpm|yarn)\s+run\s+(build|test)\b"),
     lambda m: f"{m.group(1)} run {m.group(2)}"),
    (re.compile(r"^(npm|pnpm|yarn)\s+(test|ci|install)\b"), lambda m: f"{m.group(1)} {m.group(2)}"),
    (re.compile(r"^npx\s+hyperframes\s+render\b"), lambda m: "npx hyperframes render"),
    (re.compile(r"^npx\s+(tsc|ng|vitest|eslint|prettier)\b"), lambda m: f"npx {m.group(1)}"),
    (re.compile(r"^pytest\b"), lambda m: "pytest"),
    (re.compile(r"^ffmpeg\b"), lambda m: "ffmpeg"),
    (re.compile(r"^ffprobe\b"), lambda m: "ffprobe"),
    (re.compile(r"^harness\s+(" + "|".join(_HARNESS_SUBCOMMANDS) + r")\b"),
     lambda m: f"harness {m.group(1)}"),
    (re.compile(r"^bash\s+(" + "|".join(re.escape(s) for s in _BASH_SCRIPTS) + r")\b"),
     lambda m: f"bash {m.group(1)}"),
]


def command_label(raw: Optional[str]) -> Optional[str]:
    """Brief round 5 item 1: a CONSTANT string from `_LABEL_TABLE`, or ``None`` — never a piece of
    ``raw``, for a recognized shape or not. Never raises."""
    if not isinstance(raw, str) or not raw.strip():
        return None
    for piece in _LABEL_SPLIT_RE.split(raw):
        piece = piece.strip()
        if not piece:
            continue
        for pattern, build in _LABEL_TABLE:
            m = pattern.match(piece)
            if m:
                return build(m)
    return None


# Output (item 2): a line built ONLY from small integers taken off a known result pattern, for
# TEST/BUILD/RENDER labels only — every other label, or no match at all, gives "".
_TEST_LABELS = {"pytest", "swift test", "xcodebuild test", "dotnet test", "npm test", "pnpm test",
                "yarn test", "npm run test", "pnpm run test", "yarn run test",
                "bash Tools/test.sh", "bash Tools/test-server.sh"}
_BUILD_LABELS = {"swift build", "xcodebuild build", "dotnet build",
                  "npm run build", "pnpm run build", "yarn run build"}
_RENDER_LABELS = {"npx hyperframes render"}

_PASSED_RE = re.compile(r"\b(\d{1,5})\s+passed\b")
_FAILED_RE = re.compile(r"\b(\d{1,5})\s+failed\b")
_BUILD_OK_RE = re.compile(r"\bBUILD SUCCEEDED\b|\bbuild succeeded\b|Build complete!", re.I)
_BUILD_FAIL_RE = re.compile(r"\bBUILD FAILED\b|\bbuild failed\b", re.I)
_RENDER_FRAME_RE = re.compile(r"\bframe\s+(\d{1,5})\s*/\s*(\d{1,5})\b", re.I)


def output_label(label: str, raw_output: Optional[str]) -> str:
    """Brief item 2: ``""`` unless ``label`` is a known test/build/render label AND a known
    result pattern is found — then a line built from the pattern's own (<=5 digit) integers, in
    this module's own words. Never raises."""
    if not isinstance(raw_output, str) or not raw_output:
        return ""
    if label in _TEST_LABELS:
        mp, mf = _PASSED_RE.search(raw_output), _FAILED_RE.search(raw_output)
        if not mp and not mf:
            return ""
        return f"{int(mp.group(1)) if mp else 0} passed, {int(mf.group(1)) if mf else 0} failed"
    if label in _BUILD_LABELS:
        if _BUILD_FAIL_RE.search(raw_output):
            return "Build failed"
        if _BUILD_OK_RE.search(raw_output):
            return "Build succeeded"
        return ""
    if label in _RENDER_LABELS:
        m = _RENDER_FRAME_RE.search(raw_output)
        return f"rendering frame {int(m.group(1))}/{int(m.group(2))}" if m else ""
    return ""


# Steps (item 3): read/edit show a base name only when its extension is on this fixed list AND
# the name itself passes the present per-line rule; everything else is a fixed phrase.
_READ_EDIT_EXTENSIONS = {"swift", "py", "ts", "tsx", "js", "html", "css", "scss", "md", "json",
                          "yml", "cs", "kt", "xml", "sh", "txt", "glsl", "plist", "png", "jpg",
                          "mp4"}
_BASENAME_RE = re.compile(r"([\w.\-]+)\.([A-Za-z0-9]+)(?!\w)")


def _read_edit_basename(arg: Optional[str]) -> Optional[str]:
    """The rightmost ``name.ext``-shaped token whose extension is on `_READ_EDIT_EXTENSIONS` and
    which itself passes the present per-line rule — the file's own base name, stripped of any
    path. ``None`` when no such token exists."""
    if not arg:
        return None
    for m in reversed(list(_BASENAME_RE.finditer(arg))):
        if m.group(2).lower() in _READ_EDIT_EXTENSIONS:
            basename = f"{m.group(1).rsplit('/', 1)[-1]}.{m.group(2)}"
            if not _line_could_hold_secret(basename):
                return basename
    return None


_STEP_FIXED_PHRASES = {"search": "Search the code", "agent": "Delegate a task",
                        "script": "Run a script", "vision": "Look at an image",
                        "other": "Call a tool"}


def _step_label(kind: str, tool_name: str, arg: str) -> str:
    """Brief item 3's per-kind rule — a CONSTANT phrase, a base name from the fixed extension
    list, or a label from `command_label`; never anything else of ``arg``."""
    if kind == "terminal":
        label = command_label(arg)
        return f"Run {label}" if label else "Run a command"
    if kind in ("read", "edit"):
        verb = "Read" if kind == "read" else "Edit"
        basename = _read_edit_basename(arg)
        return f"{verb} {basename}" if basename else f"{verb} a file"
    if kind == "web":
        return "Search the web" if tool_name in ("web_search", "mcp__web_search") else "Read a page"
    return _STEP_FIXED_PHRASES.get(kind, "Call a tool")


def build_steps(lines: list, state: Optional[str] = None, stats: Optional[dict] = None) -> list:
    """The last ``MAX_STEPS`` tool-call lines as readable ``HuddleStep`` dicts, oldest first.
    ``state`` (brief item 3, \"finished agents\"): the checklist's own idea of \"what's happening
    now\" must match the agent's real state — a done agent shows every step done, a failed one
    shows its last step failed.
    Brief round 5 item 3: `_step_label` returns ONLY a fixed phrase, a base name from a fixed
    extension list, or a `command_label` — never a slice of the raw argument, so there is nothing
    left for Hermes' own availability to gate here (unlike round 3/4, which hid an argument
    outright without it)."""
    tool_lines = [(ts, rest) for ts, role, rest in lines if role == "tool"]
    tool_lines = tool_lines[-MAX_STEPS:]
    steps = []
    for i, (ts, rest) in enumerate(tool_lines):
        m = _TOOL_CALL.match(rest.strip())
        tool_name = m.group(1) if m else rest.strip().split("(")[0] or "tool"
        arg = m.group(2) if m else ""
        kind = _KIND_BY_TOOL.get(tool_name, "other")
        label = _step_label(kind, tool_name, arg)
        steps.append({"id": f"step-{i}", "kind": kind, "label": label[:160], "state": "done"})
    if steps:
        steps[-1]["state"] = _last_step_state(state)
    return steps


def _last_step_state(state: Optional[str]) -> str:
    """Brief item 3: ``done`` -> every step done, ``failed`` -> the last step failed, otherwise
    (``working``/``idle``, no overall state given) the last step is still ``running``."""
    if state == "failed":
        return "failed"
    if state in ("done", "idle"):
        return "done"
    return "running"


def _extract_terminal_raw(lines: list) -> Optional[tuple]:
    """``(raw_command, raw_output, output_parsed)`` for the LAST terminal tool call in `lines`,
    taken straight off the log. None when there is no terminal call at all. ``output_parsed`` is
    False when the result line's JSON did not parse (the log writer cut it mid-field) — that case
    never produces an output line either way."""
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
    output_parsed = True
    if last_idx is not None and last_idx + 1 < len(lines):
        _, role, rest = lines[last_idx + 1]
        if role == "result":
            m = _RESULT_JSON.search(rest)
            if m:
                try:
                    payload = json.loads(m.group(0))
                    output = str(payload.get("output") or "")
                except (ValueError, TypeError):
                    output, output_parsed = "", False
            else:
                output, output_parsed = "", False
    return last_cmd, output, output_parsed


def build_terminal(lines: list, stats: Optional[dict] = None) -> Optional[dict]:
    """The last terminal tool call's constant label + any number-only output line.
    Brief round 5 items 1-2 (replacing round 4's allowlist, which still COPIED a recognized
    command/output through — PM's 3rd attack found secrets in both an allowed command's own
    arguments and an allowed tool's own output): `command_label` recognizes a known SHAPE and
    returns a CONSTANT string, never input text; when it returns ``None`` the WHOLE terminal
    snapshot is omitted (the contract allows ``terminal: null``). `output_label` then builds the
    ONLY output text ever shown — a line of small integers, for a fixed set of test/build/render
    labels only; every other case is ``""``.
    ``stats`` (optional, never part of the feed contract): bumps `commands_total`/
    `commands_labelled` for the brief's own \"how many are labelled\" count."""
    raw = _extract_terminal_raw(lines)
    if raw is None:
        return None
    raw_command, raw_output, output_parsed = raw
    label = command_label(raw_command)
    if stats is not None:
        stats["commands_total"] = stats.get("commands_total", 0) + 1
        stats["commands_labelled"] = stats.get("commands_labelled", 0) + (1 if label else 0)
    if label is None:
        return None
    output = output_label(label, raw_output) if output_parsed else ""
    return {"command": label, "output": output}



def build_progress(lines: list) -> Optional[dict]:
    for ts, role, rest in reversed(lines):
        if role not in ("think", "assistant"):
            continue
        m = None
        for m in _PCT_RE.finditer(rest):
            pass
        if m:
            label = redact(m.group(2).strip().splitlines()[0], "working")[:120] or None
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
    g = redact(goal or "", task_role(goal))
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


# ------------------------------------------------------------------------------ round-2: PM rows

PM_ACTIVITY_WINDOW_S = 5 * 60   # brief item 4 (round 3): "activity in the last 5 minutes" — the
                                 # round 6 item 1 FALLBACK only, once the turn lease itself cannot
                                 # be read; a live lease now decides "working" directly.

# A row (display_kind, metadata) a "real" user turn-start, mirroring the gateway's own
# isUserTurn (ui-tui/src/app/slash/canonicalSessionCommands.ts): role='user' AND display_kind is
# NULL or 'steer' — any other display_kind (a producer notice, an internal notification, a
# plugin card, …) is synthetic and must never be read as the start of a new turn (brief round 6
# item 2's own instruction).
_REAL_USER_DISPLAY_KINDS = (None, "", "steer")


def _is_real_user_turn_row(role: str, display_kind: Optional[str]) -> bool:
    return role == "user" and display_kind in _REAL_USER_DISPLAY_KINDS


def _turn_lease_is_live(state_db: str, conversation_id: Optional[str], now: float) -> Optional[bool]:
    """Brief round 6 item 1: whether session_turn_leases (keyed by the conversation —
    compression_lineage_root, matching how the gateway writes/renews/releases it:
    persistence/sqlite/authority/coordination.py) holds a live lease (expires_at > now)
    for this conversation. None when the table itself could not be read at all (missing,
    locked, an older schema) — the caller then falls back to the message-shape heuristic, never
    to a best-effort guess here. A row with no live lease is False, not None."""
    if not conversation_id:
        return None
    try:
        con = _sqlite_ro(state_db)
        try:
            row = con.execute(
                "SELECT expires_at FROM session_turn_leases WHERE conversation_id=?",
                (conversation_id,)).fetchone()
        finally:
            con.close()
    except sqlite3.Error:
        return None
    if row is None:
        return False
    try:
        return float(row[0]) > now
    except (TypeError, ValueError):
        return False


def _last_message_is_final_reply(state_db: str, session_id: str) -> Optional[bool]:
    """Brief round 6 item 1's own fallback signal, once the turn lease table cannot be read: True
    when the session's own LAST message row is a finished assistant reply with no tool calls
    (finish_reason='stop', no tool_calls) — mirrors the gateway's own
    session_rules/turns.py::OPEN_TURN_TAIL_ROLES test for "the turn is open" (role in
    ('user', 'tool') or (role == 'assistant' and has_tool_calls)), inverted: this is exactly the
    one case where it is NOT open. False for any other last-row shape (a tool call still awaiting
    its result, a user message, a reply that itself dispatched further tool calls) — the caller
    then falls back further, to the plain activity window. None when the row/table itself
    could not be read (an older schema, a locked db)."""
    if not session_id:
        return None
    try:
        con = _sqlite_ro(state_db)
        try:
            row = con.execute(
                "SELECT role, finish_reason, tool_calls FROM messages WHERE session_id=? "
                "ORDER BY id DESC LIMIT 1", (session_id,)).fetchone()
        finally:
            con.close()
    except sqlite3.Error:
        return None
    if row is None:
        return None
    role, finish_reason, tool_calls = row
    if role != "assistant":
        return False
    has_tool_calls = bool(tool_calls) and str(tool_calls).strip() not in ("", "[]", "null", "{}")
    return finish_reason == "stop" and not has_tool_calls


def pm_is_working(state_db: str, session_id: Optional[str], *, has_running_delegation: bool,
                   last_activity_at: Optional[float], now: float) -> bool:
    """Brief round 6 item 1: a running delegation always wins; otherwise a LIVE turn lease on the
    session's own compression lineage root decides directly (replacing the plain activity window
    this used to rely on, which is why a PM that had just replied still read "working" minutes
    later — its real last activity was its OWN reply, always "recent" by definition). When the
    lease table itself cannot be read at all, the last message's own shape decides instead: a
    finished reply is NOT working; anything else (still mid-turn) falls back to the plain
    activity window, same as before."""
    if has_running_delegation:
        return True
    if not session_id:
        return False
    conversation_id = compression_lineage_root(state_db, session_id)
    lease_live = _turn_lease_is_live(state_db, conversation_id, now)
    if lease_live is not None:
        return lease_live
    final_reply = _last_message_is_final_reply(state_db, session_id)
    if final_reply is True:
        return False
    return last_activity_at is not None and (now - last_activity_at) < PM_ACTIVITY_WINDOW_S


def pm_state_and_working_since(*, is_working: bool,
                                has_running_delegation: bool,
                                earliest_running_dispatched_at: Optional[float],
                                last_activity_at: Optional[float],
                                latest_user_message_at: Optional[float] = None,
                                last_percent: Optional[int]) -> tuple:
    """(state, working_since) for a PM row. is_working (brief round 6 item 1 —
    pm_is_working) decides working vs not; a finished turn is done when its own last
    percent was 100, else idle.
    working_since (round 3 item 4 fix — the ORIGINAL round-2 version used last_activity_at
    here, which moves on every step, so a row Johnny crossed off mentally kept coming back):
    the earliest dispatch time of its currently-running delegations when one exists (unaffected by
    a SECOND delegation starting later in the SAME turn, since it is the EARLIEST, not the
    latest); with no running delegation, the start of the CURRENT TURN — the session's own latest
    user message timestamp — which only moves forward on a genuinely NEW user message, never
    on an assistant step in between. Falls back to last_activity_at only when no user message
    timestamp is available at all (an older/degraded read)."""
    if is_working:
        if has_running_delegation:
            working_since = earliest_running_dispatched_at
        elif latest_user_message_at is not None:
            working_since = latest_user_message_at
        else:
            working_since = last_activity_at
        return "working", working_since
    if last_percent == 100:
        return "done", None
    return "idle", None


# ------------------------------------------------------------- round 6 items 2-3: PM activity

_SENTENCE_END_RE = re.compile(r"(?<=[.!?])\s+")
_MD_LINK_RE = re.compile(r"\[([^\]]*)\]\([^)]*\)")
_MD_MARKS_RE = re.compile(r"\*\*|__|`|^\s*(?:#{1,6}|>|[-*])\s+")


def _plain_first_line(text: str) -> str:
    """The first non-empty line without Markdown marks."""
    for line in (text or "").splitlines():
        plain = _MD_MARKS_RE.sub("", _MD_LINK_RE.sub(r"\1", line)).strip()
        if plain:
            return plain
    return ""


def _opening(line: str, limit: int = 120) -> str:
    """As many whole sentences of ``line`` as fit in ``limit`` ("Gates pass." alone says little),
    at least the first one, cut at a word when that one is too long."""
    out = ""
    for sentence in _SENTENCE_END_RE.split(line):
        joined = f"{out} {sentence}".strip()
        if len(joined) > limit:
            break
        out = joined
    if out:
        return out
    return (line[:limit].rsplit(" ", 1)[0] or line[:limit]).rstrip() + "\u2026"


# PM sentences are prose, which `redact()`'s key=value patterns do not cover ("I used X as the FTP
# password"). A line that talks about a secret AND holds a token that could be one is dropped.
_SECRET_TALK_RE = re.compile(
    r"\b(?:pass(?:word|phrase|code|wd)s?|pwd?|pin|otp|secrets?|tokens?|cred(?:ential)?s?|(?:api[ -]?)?keys?"
    r"|logins?|(?:log|sign)(?:ged|ed)?[ -]?in|auth"
    r"|(?:login|access|verification|security|one-time|2fa) codes?|code is)\b", re.I)
# A command line with options quoted in prose ("running sqlcmd -P X"), or a user:value pair: dropped.
_COMMAND_IN_PROSE_RE = re.compile(r"(?:^|\s)-{1,2}[A-Za-z]|\S:[^\s/]*\d|(?:^|\s)[A-Za-z_]+=\S")
_HARMLESS_NUMBER_RE = re.compile(r"(?:v?\d+(?:\.\d+)+|\d{1,3}%?)")


_SHORT_SHA_RE = re.compile(r"[0-9a-f]{7,12}")


def _is_mixed_token(token: str) -> bool:
    """A long word mixing letters and digits that is neither a version nor a short commit id: the
    shape most passwords and keys have, whatever the sentence around it says."""
    token = token.strip(".,;:()\"'")
    if len(token) < 8 or _HARMLESS_NUMBER_RE.fullmatch(token) or _SHORT_SHA_RE.fullmatch(token):
        return False
    return any(c.isdigit() for c in token) and any(c.isalpha() for c in token)


def _could_be_secret_token(token: str) -> bool:
    token = token.strip(".,;:()\"'")
    if _HARMLESS_NUMBER_RE.fullmatch(token):
        return False
    return any(c.isdigit() for c in token) or bool(re.search(r"\w[!#$%^&*]", token))


def _safe_line(raw: str) -> Optional[str]:
    """``raw`` without Markdown, or ``None`` when any part of the WHOLE line could be a secret.
    Always called before shortening: a keyword after the cut must still count."""
    plain = _plain_first_line(raw)
    if not plain or redact(plain) != plain or redact(raw) != raw:
        return None
    if not plain.isprintable() or _COMMAND_IN_PROSE_RE.search(plain):
        return None
    if any(_is_mixed_token(t) for t in plain.split()):
        return None
    if _SECRET_TALK_RE.search(plain) and any(_could_be_secret_token(t) for t in plain.split()):
        return None
    return plain


def _tool_call_name_and_command(tc: Any) -> tuple:
    """``(tool_name, command_text)`` for one parsed ``tool_calls`` entry (the gateway's own shape:
    ``{"function": {"name": ..., "arguments": "<json>"}}``, mirroring ``agent/tool_history_as_text.py``).
    ``command_text`` is the raw shell command ONLY for a terminal call — the single argument value
    `_step_label`'s terminal rule ever needs; every other kind's fixed phrase ignores its own
    argument entirely, so nothing else is ever extracted from ``arguments`` at all (brief item 4:
    no other argument value is read, retained, or shown)."""
    fn = tc.get("function") if isinstance(tc, dict) else None
    if not isinstance(fn, dict):
        return "", ""
    name = fn.get("name") or ""
    command = ""
    if name in ("terminal", "mcp__terminal"):
        raw_args = fn.get("arguments")
        if isinstance(raw_args, str):
            try:
                parsed = json.loads(raw_args)
            except (ValueError, TypeError):
                parsed = None
            if isinstance(parsed, dict):
                command = str(parsed.get("command") or "")
        elif isinstance(raw_args, dict):
            command = str(raw_args.get("command") or "")
    return name, command


_BARE_TOOL_FALLBACKS = ("Run a command", "Call a tool")


def pm_turn_activity(state_db: str, session_id: Optional[str]) -> dict:
    """``{"steps": [...], "status_line": Optional[str], "percent": Optional[int]}`` for a PM row,
    built from the CURRENT TURN ONLY (brief items 2-3): every message strictly after the latest
    REAL user row (`_is_real_user_turn_row` — a synthetic row, e.g. a producer notice, never
    starts a turn). Reads ONLY ``role``, ``finish_reason``, ``display_kind``, ``tool_calls`` and
    ``content`` of ASSISTANT rows (brief item 4) — never user text, tool results, or any
    reasoning column; bounded to the last 200 rows (this is polled every few seconds against
    sessions with hundreds of large rows — brief's own cost note). Every sentence (a PROGRESS
    line, an assistant message's own first sentence, a finished turn's final reply) goes through
    `_safe_line` — `redact()` plus a stricter rule for prose about secrets — and is DROPPED,
    never shown masked, the moment that gate changes it. Without the real Hermes redactor: no
    sentence steps or PROGRESS line at all, constant tool labels only (brief item 4).
    Degrades to ``{"steps": [], "status_line": None, "percent": None}`` on any read error."""
    empty = {"steps": [], "status_line": None, "percent": None}
    if not session_id:
        return empty
    try:
        con = _sqlite_ro(state_db)
        try:
            rows = con.execute(
                "SELECT role, finish_reason, display_kind, tool_calls, content "
                "FROM messages WHERE session_id=? ORDER BY id DESC LIMIT 200", (session_id,)
            ).fetchall()
        finally:
            con.close()
    except sqlite3.Error:
        return empty
    if not rows:
        return empty

    turn_rows = []   # oldest first, current turn only
    for role, finish_reason, display_kind, tool_calls, content in rows:
        if _is_real_user_turn_row(role, display_kind):
            break
        turn_rows.append((role, finish_reason, display_kind, tool_calls, content))
    turn_rows.reverse()
    if not turn_rows:
        return empty

    available = redactor_available()
    steps: list = []
    percent: Optional[int] = None
    status_line: Optional[str] = None   # the newest update wins, PROGRESS line or sentence

    for idx, (role, finish_reason, display_kind, tool_calls_raw, content) in enumerate(turn_rows):
        if role != "assistant":
            continue
        text = (content or "").strip()
        has_text = bool(text)
        tool_calls: list = []
        if tool_calls_raw:
            try:
                parsed = (json.loads(tool_calls_raw) if isinstance(tool_calls_raw, str)
                          else tool_calls_raw)
            except (ValueError, TypeError):
                parsed = None
            if isinstance(parsed, list):
                tool_calls = parsed
        has_tools = bool(tool_calls)
        is_last_row = idx == len(turn_rows) - 1
        is_final_reply = has_text and not has_tools and finish_reason == "stop"

        progress_line: Optional[str] = None
        sentence: Optional[str] = None
        if available and has_text and (has_tools or (is_last_row and is_final_reply)):
            first_line = next((ln for ln in text.splitlines() if ln.strip()), "")
            safe = None if _PCT_RE.search(first_line) else _safe_line(first_line)
            sentence = _opening(safe) if safe else None

        if has_text:
            m = None
            for m in _PCT_RE.finditer(text):
                pass
            if m:
                percent = int(m.group(1))   # the NUMBER alone is never sensitive; always kept
                if available:
                    raw_line = m.group(2).strip().splitlines()[0] if m.group(2).strip() else ""
                    safe = _safe_line(raw_line)
                    progress_line = _opening(safe) if safe else None

        status_line = progress_line or sentence or status_line
        if sentence:   # goes before the tool calls it announces
            steps.append({"kind": "other", "label": sentence, "_sentence": True})

        if has_tools:
            for tc in tool_calls:
                name, command = _tool_call_name_and_command(tc)
                kind = _KIND_BY_TOOL.get(name, "other")
                label = _step_label(kind, name, command)
                last = steps[-1] if steps else None
                if last and not last["_sentence"] and last["kind"] == kind and last["label"] == label:
                    continue   # brief item 2: consecutive identical labels collapse into one
                steps.append({"kind": kind, "label": label, "_sentence": False})

    has_sentence_step = any(s["_sentence"] for s in steps)
    if has_sentence_step:
        # brief item 2: "drop a bare 'Run a command'/'Call a tool' when the turn has any
        # sentence step" — these two labels are exactly the "nothing recognized" fallbacks.
        steps = [s for s in steps if s["label"] not in _BARE_TOOL_FALLBACKS]
    if len(steps) > MAX_STEPS:
        # brief item 2: "when the list is too long drop TOOL steps before these [sentence
        # steps]" — drop oldest tool-derived steps first, keep every sentence step.
        keep = list(steps)
        while len(keep) > MAX_STEPS:
            for i, s in enumerate(keep):
                if not s["_sentence"]:
                    del keep[i]
                    break
            else:
                break   # nothing left to drop but sentence steps — last-resort cap below
        steps = keep[-MAX_STEPS:]

    for s in steps:
        s.pop("_sentence", None)   # internal only, never part of the feed contract
    return {"steps": steps, "status_line": status_line, "percent": percent}


def build_pm_agent_row(roots: dict, session_id: str, group_id: str, slack_url: Optional[str],
                        info: dict, has_running_delegation: bool,
                        earliest_running_dispatched_at: Optional[float], now: float) -> dict:
    """One PM ``HuddleAgent`` dict — brief round 6 items 1-3, shared by both PM-insertion sites in
    `build_feed` so the state/steps/status-line rules exist in exactly one place."""
    state_db = roots["state_db"]
    is_working = pm_is_working(state_db, session_id, has_running_delegation=has_running_delegation,
                                last_activity_at=info.get("last_activity_at"), now=now)
    available = redactor_available()
    activity = pm_turn_activity(state_db, session_id)
    percent = activity["percent"]
    state, working_since = pm_state_and_working_since(
        is_working=is_working, has_running_delegation=has_running_delegation,
        earliest_running_dispatched_at=earliest_running_dispatched_at,
        last_activity_at=info.get("last_activity_at"),
        latest_user_message_at=info.get("latest_user_message_at"),
        last_percent=percent)
    fallback_word = "working" if state == "working" else "Waiting for you"
    status_line = (activity["status_line"] or fallback_word) if available \
        else _reduced_free_text(state, percent)
    steps = [{"id": f"pm-step-{i}", "kind": s["kind"], "label": s["label"], "state": "done"}
             for i, s in enumerate(activity["steps"])]
    if steps and state == "working":
        steps[-1]["state"] = "running"
    return {
        "id": f"pm-{session_id}",
        "group_id": group_id,
        "role": "pm",
        "title": "PM",   # brief item 5 (round 3) dedupes/finalizes this once every group is assembled
        "_session_title": info.get("title") if available else None,
        "status_line": status_line,
        "state": state,
        "progress": ({"completed": None, "total": None, "label": None, "percent": percent}
                     if percent is not None else None),
        "steps": steps,
        "terminal": None,
        "slack_url": slack_url,
        "requests": [],
        "updated_at": info.get("updated_at") or now,
        "working_since": working_since,
        "session_id": pm_session_id(state_db, session_id, info.get("source")),
    }


def pm_title(group_title: str) -> str:
    """Superseded by round 3 item 5's `_dedupe_pm_titles_in_group`: the PM row's title is now a
    bare "PM" (the group's own header already names the project — repeating it, as this used to
    do, was the round-2 bug). Kept only so an external caller using the old name degrades
    harmlessly rather than hitting an AttributeError."""
    return "PM"


def _session_row(con, session_id: str) -> Optional[dict]:
    cur = con.execute(
        "SELECT id, parent_session_id, model_config, end_reason, source "
        "FROM sessions WHERE id=?", (session_id,))
    row = cur.fetchone()
    if row is None:
        return None
    return {"id": row[0], "parent_session_id": row[1], "model_config": row[2],
            "end_reason": row[3], "source": row[4]}


def _is_fork_child_row(row: dict) -> bool:
    """Ported from ``persistence/sqlite/conversation/_store/messages.py::_is_explicit_branch_session``
    (read-only grep, never imported — this plugin cannot reach into the gateway's own live
    objects): a branch/delegate/tool child is its own conversation, not a compression
    continuation, so the lineage walk must stop there."""
    if row.get("source") == "tool":
        return True
    cfg = row.get("model_config")
    if isinstance(cfg, str):
        try:
            cfg = json.loads(cfg)
        except ValueError:
            return False
    if not isinstance(cfg, dict):
        return False
    markers = (cfg.get("_branched_from"), cfg.get("_delegate_from"))
    parent_id = row.get("parent_session_id")
    return (parent_id in markers) if parent_id else any(m is not None for m in markers)


def _is_compression_child_row(con, row: dict) -> bool:
    parent_id = row.get("parent_session_id")
    if not parent_id or _is_fork_child_row(row):
        return False
    parent = _session_row(con, parent_id)
    return bool(parent and parent.get("end_reason") == "compression")


def compression_lineage_root(state_db: str, session_id: str) -> str:
    """The id ``session.resume`` accepts (brief item 6): the root of ``session_id``'s own
    compression lineage, mirroring the gateway's
    ``persistence/sqlite/conversation/_store/compression.py::get_compression_lineage`` /
    ``gateway/session_authority.py::SessionAuthority.logical_owner`` (read-only grep, never
    imported or called against the live gateway — see ``Server/huddle/README.md``). Degrades to
    ``session_id`` unchanged on any read error, a missing row, a fork child, or an older/fixture
    schema that lacks these columns (``sqlite3.OperationalError`` is a ``sqlite3.Error``)."""
    try:
        con = _sqlite_ro(state_db)
    except sqlite3.Error:
        return session_id
    try:
        root = _session_row(con, session_id)
        if root is None or _is_fork_child_row(root):
            return session_id
        seen = {root["id"]}
        while _is_compression_child_row(con, root):
            parent = _session_row(con, root["parent_session_id"])
            if not parent or parent["id"] in seen:
                break
            root = parent
            seen.add(root["id"])
        return root["id"]
    except sqlite3.Error:
        return session_id
    finally:
        con.close()


def pm_session_id(state_db: str, session_id: Optional[str], source: Optional[str]) -> Optional[str]:
    """``HuddleAgent.session_id`` (feed contract field 6, new in round 2): only on a PM row whose
    OWN session started in Slack — ``sessions.source`` is the gateway's own platform-of-origin
    column, read directly off the PM's row rather than re-parsed from a delegation's composite
    ``origin_session`` key. Null for every other source (local/cron/CLI/webhook/etc degrade here
    automatically: their ``source`` is never ``"slack"``)."""
    if source != "slack" or not session_id:
        return None
    return compression_lineage_root(state_db, session_id)


def read_slack_channel_sessions(state_db: str, now: float) -> list:
    """Every Slack *channel* session (``chat_type == "group"``, i.e. not a DM) active in the last
    24h, whether or not it ever delegated (brief item 5: "PMs without subagents are missing").
    Filtering on ``sessions.source == "slack"`` already skips cron/local/CLI/iMessage/etc — only a
    real messaging-platform row carries that value (same column ``pm_session_id`` reads). Degrades
    to ``[]`` on any read error or older/fixture schema missing these columns."""
    try:
        con = _sqlite_ro(state_db)
        try:
            rows = con.execute(
                "SELECT id, chat_id, origin_json, last_activity_at FROM sessions "
                "WHERE source='slack' AND chat_type='group'"
            ).fetchall()
        finally:
            con.close()
    except sqlite3.Error:
        return []
    out = []
    for sid, chat_id, origin_json, last_activity_at in rows:
        if last_activity_at is None or now - last_activity_at >= ACTIVE_WINDOW_S:
            continue
        chat_name = None
        try:
            origin = json.loads(origin_json) if origin_json else None
        except ValueError:
            origin = None
        if isinstance(origin, dict):
            chat_name = origin.get("chat_name")
        if chat_name:
            chat_name = chat_name.lstrip("#")   # brief item 6: a stored chat name can lead with "#"
        out.append({"session_id": sid, "channel": chat_id, "chat_name": chat_name})
    return out


# --------------------------------------------------------------------------------------- build

def _reduced_free_text(state: Optional[str] = None, percent: Optional[int] = None) -> str:
    """Brief round 3 item 3: without the real Hermes redactor, free text (goal/title, status
    line, progress label, group/session titles) reduces to state words and a percent — never the
    text itself, the same hard-gate reasoning `build_terminal`/`build_steps` already apply (this
    module's own smaller pattern set is not trusted alone as the SOLE defense)."""
    parts = []
    if state:
        parts.append(state)
    if percent is not None:
        parts.append(f"{percent}%")
    return " ".join(parts) if parts else "working"


def build_agent_from_task(delegation_id: str, idx: int, task: dict, group_id: str,
                           started_str: Optional[str], delegation_root: str, now: float,
                           stats: Optional[dict] = None) -> dict:
    log_path = task.get("log") or ""
    lines = _parse_log_lines(_tail_text(log_path))
    working_since, updated_at = compute_timestamps(started_str, lines, now)
    status = task.get("status")
    state = task_state(status, updated_at, now)
    progress = build_progress(lines)
    available = redactor_available()
    percent = (progress or {}).get("percent")
    if available:
        title = task_title(task.get("goal"))
        status_line = (progress or {}).get("label") or status or "working"
    else:
        title = _reduced_free_text(state, percent)
        status_line = _reduced_free_text(state, percent)
        if progress is not None:
            progress = {**progress, "label": None}
    return {
        "id": f"{delegation_id}-{idx}",
        "group_id": group_id,
        "role": task_role(task.get("goal")),
        "title": title,
        "status_line": status_line,
        "state": state,
        "progress": progress,
        "steps": build_steps(lines, state, stats=stats),
        "terminal": build_terminal(lines, stats=stats),
        "slack_url": None,
        "requests": [],   # see Server/huddle/README.md: no supported cross-process read exists
        "updated_at": updated_at,
        "working_since": working_since if state == "working" else None,
        "session_id": None,   # brief item 6: only ever set on a PM row, never a member's
    }


def _dedupe_pm_titles_in_group(agents: list) -> None:
    """Brief item 5: several PM rows in one group (multiple active Slack threads in the same
    project/channel) used to all read the identical "<project> PM" title. In place, per group:
    the single NEWEST PM (by its own ``updated_at``) keeps a bare "PM" — the group's own header
    already names the project, so repeating it on every PM row was the actual bug. Every OTHER PM
    row in the same group gets its own session title instead (already redacted by `pm_progress`),
    cut to 40 characters, or "PM · <n>" when that session never got one, or when the real Hermes
    redactor was unavailable (no free text is trusted there — brief item 3 — so the fallback
    numbering is used unconditionally instead). The temporary `_session_title` scratch field this
    reads is removed from every agent before returning; it is never part of the feed contract."""
    pm_rows = [a for a in agents if a.get("role") == "pm"]
    if len(pm_rows) == 1:
        pm_rows[0]["title"] = "PM"
    elif pm_rows:
        newest = max(pm_rows, key=lambda a: a.get("updated_at") or 0)
        n = 2
        for a in pm_rows:
            if a is newest:
                a["title"] = "PM"
                continue
            session_title = (a.get("_session_title") or "").strip()
            a["title"] = session_title[:40] if session_title else f"PM · {n}"
            n += 1
    for a in pm_rows:
        a.pop("_session_title", None)


def _group_sort_key(group: dict) -> tuple:
    """Brief item 7: "working first, then newest activity, ties by id" — a stable order so a
    group never visibly reshuffles between two polls of the same real state."""
    agents = group.get("agents") or []
    has_working = any(a.get("state") == "working" for a in agents)
    newest_activity = max((a.get("updated_at") or 0) for a in agents) if agents else 0
    return (0 if has_working else 1, -newest_activity, group.get("id") or "")


def _final_document_scrub(feed: dict) -> dict:
    """Last-resort safety net before any feed ever leaves this module: per-FIELD redaction (every
    string above already went through ``redact()``) can still miss something Hermes' own redactor
    only flags with different surrounding context, or on a later call — observed directly against
    this box's own live data, not assumed: the exact same string, run through
    ``redact_sensitive_text`` again on its own, sometimes still comes back changed, even though a
    second call right after THAT is always a no-op. Walk every string leaf one more time; any leaf
    Hermes still wants to change gets blanked to a fixed placeholder instead of returned — this is
    what actually makes the brief's own \"Done\" bar true (\"running [Hermes] over the complete JSON
    must change nothing\"), whatever the underlying cause."""
    if _HERMES_REDACT is None:
        return feed

    def scrub(obj):
        if isinstance(obj, dict):
            return {k: scrub(v) for k, v in obj.items()}
        if isinstance(obj, list):
            return [scrub(v) for v in obj]
        if isinstance(obj, str) and obj:
            rescanned = _HERMES_REDACT(obj, force=True)
            if rescanned != obj:
                return "[redacted]"
        return obj

    return scrub(feed)


def build_feed(roots: Optional[dict] = None, now: Optional[float] = None,
                stats: Optional[dict] = None) -> dict:
    """``HuddleFeed`` (docs/design/feed-contract.md), built from real files/DB rows. Never
    raises: any source that is missing, locked or malformed degrades to "skip this entry", never
    a 500. ``stats`` (optional, never part of the feed contract itself — a plain dict this
    function bumps ``terminal_lines_total``/``terminal_lines_hidden``/``steps_total``/
    ``steps_hidden`` on): the brief's own ask, "report how many of the real terminal lines and
    steps are hidden, as counts", read by a script/test, never printed as content."""
    roots = {**DEFAULT_ROOTS, **(roots or {})}
    now = now if now is not None else time.time()

    groups: dict[str, dict] = {}
    group_pm_candidate: dict[str, tuple] = {}   # group_id -> (dispatched_at, parent_session_id)

    delegations = read_delegations(roots["state_db"], now)

    # Brief item 8, "too many finished members": the newest delegation BATCH (one dispatch event)
    # of each PM plus anything still running; an older, now-finished batch's members drop out
    # once a newer batch exists for the same PM.
    newest_dispatched_by_parent: dict[str, float] = {}
    running_earliest_dispatched_by_parent: dict[str, float] = {}
    for deleg in delegations:
        pid = deleg.get("parent_session_id")
        if not pid:
            continue
        dispatched = deleg.get("dispatched_at") or 0
        if dispatched > newest_dispatched_by_parent.get(pid, -1):
            newest_dispatched_by_parent[pid] = dispatched
        if deleg.get("state") == "running":
            if pid not in running_earliest_dispatched_by_parent or dispatched < running_earliest_dispatched_by_parent[pid]:
                running_earliest_dispatched_by_parent[pid] = dispatched

    for deleg in delegations:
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

        pid = deleg.get("parent_session_id")
        is_newest_batch = not pid or (deleg.get("dispatched_at") or 0) >= newest_dispatched_by_parent.get(pid, 0)

        for task in manifest.get("tasks", []):
            try:
                agent = build_agent_from_task(
                    deleg["delegation_id"], task.get("index", 0), task, group_id,
                    started_str, roots["delegation_root"], now, stats=stats)
            except Exception:
                continue   # one malformed task never takes down the whole feed
            if agent["state"] == "done" and now - agent["updated_at"] > ACTIVE_WINDOW_S:
                continue
            if not is_newest_batch and agent["state"] != "working":
                continue   # brief item 8: an older, now-finished batch's members drop out
            grp["agents"].append(agent)

    covered_pm_session_ids: set = set()
    for group_id, (_, parent_session_id) in group_pm_candidate.items():
        if not parent_session_id:
            continue
        info = pm_progress(roots["state_db"], parent_session_id)
        if not info:
            continue
        covered_pm_session_ids.add(parent_session_id)
        grp = groups[group_id]
        grp["agents"].insert(0, build_pm_agent_row(
            roots, parent_session_id, group_id, grp["slack_url"], info,
            has_running_delegation=parent_session_id in running_earliest_dispatched_by_parent,
            earliest_running_dispatched_at=running_earliest_dispatched_by_parent.get(parent_session_id),
            now=now))

    # Brief item 5, "PMs without subagents are missing": every Slack channel session active in
    # the last 24h gets a group and a PM row even when it never delegated at all.
    for sess in read_slack_channel_sessions(roots["state_db"], now):
        sid = sess["session_id"]
        if sid in covered_pm_session_ids:
            continue
        info = pm_progress(roots["state_db"], sid)
        if not info:
            continue
        channel = sess["channel"]
        group_id, group_title = project_title_for_channel(channel, roots["registry_path"])
        if not group_id:
            if sess.get("chat_name"):
                group_id, group_title = channel or "other", sess["chat_name"]
            elif channel:
                group_id, group_title = channel, channel
            else:
                group_id, group_title = "other", "Other"
        grp = groups.setdefault(group_id, {
            "id": group_id, "title": group_title,
            "slack_url": slack_link(channel, None),
            "agents": [],
        })
        grp["agents"].append(build_pm_agent_row(
            roots, sid, group_id, grp["slack_url"], info,
            has_running_delegation=False, earliest_running_dispatched_at=None, now=now))
        covered_pm_session_ids.add(sid)

    for grp in groups.values():
        _dedupe_pm_titles_in_group(grp["agents"])

    groups_list = sorted((g for g in groups.values() if g["agents"]), key=_group_sort_key)
    return _final_document_scrub({
        "version": 1,
        "generated_at": now,
        "groups": groups_list,
    })
