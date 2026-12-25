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
import pytest  # noqa: E402


@pytest.fixture
def force_redactor(monkeypatch):
    """Forces `feed_core.redactor_available()` True with a pass-through stand-in, regardless of
    whether /opt/hermes exists on THIS host (it does not on a Mac CI runner — this plugin's real
    deployment target is the VPS, where it always does). Structural tests (step labels, terminal
    shape) test wiring, not Hermes' own redaction content, so a stand-in is the right double here;
    `_SECRET_PATTERNS`/`_JSON_KV_SECRET`/etc. still run unconditionally underneath it."""
    monkeypatch.setattr(feed_core, "_HERMES_REDACT", lambda text, force=False: text)


# --------------------------------------------------------------------------------- redaction
#
# Round 2 hard gate: every fake secret below is built by CONCATENATION (never a literal
# plausible-looking token in source) and assertions check the real random body is gone, not a
# specific marker string — Hermes' own redactor uses more than one output shape (a full "***" for
# JSON/env-style fields, a head/tail partial reveal for bare vendor-prefixed tokens like
# "ghp_aa...aaaa"), and the brief's own warning applies here too: a printed "***" proves nothing
# on its own, so every case below asserts the actual fake VALUE is absent from the result.

def _no_leak(original: str, redacted: str) -> bool:
    return original not in redacted


def test_redact_github_and_slack_token():
    token = "ghp_" + "a" * 36
    out = feed_core.redact(f"token {token} here")
    assert _no_leak(token, out)
    slack = "xoxb-" + "1" * 30
    out2 = feed_core.redact(f"slack {slack} here")
    assert _no_leak(slack, out2)


def test_redact_github_server_to_server_token():
    """``ghs_...`` (brief's hard-gate list) — a GitHub server-to-server token."""
    token = "ghs_" + "b" * 36
    out = feed_core.redact(f"export TOKEN={token}")
    assert _no_leak(token, out)


def test_redact_google_and_stripe_keys():
    """Google ``AIza...`` and Stripe ``sk_live_...`` (brief's hard-gate list)."""
    google = "AIza" + "C" * 35
    out = feed_core.redact(f"key={google}")
    assert _no_leak(google, out)
    stripe = "sk_live_" + "d" * 24
    out2 = feed_core.redact(f'{{"secret_key": "{stripe}"}}')
    assert _no_leak(stripe, out2)


def test_redact_aws_and_jwt_and_bearer():
    aws = "AKIA" + "A" * 16
    assert _no_leak(aws, feed_core.redact(f"key {aws} rest"))
    jwt = "eyJ" + "h" * 20 + "." + "e" * 20 + "." + "f" * 20
    assert _no_leak(jwt, feed_core.redact(f"auth={jwt}"))
    bearer_token = "z" * 40
    out = feed_core.redact(f"Authorization: Bearer {bearer_token}")
    assert _no_leak(bearer_token, out)


def test_redact_authorization_basic_header():
    """``Authorization: Basic ...`` (brief's hard-gate list, truncated example)."""
    basic = "dXNlcjpwYXNzd29yZDEyMw=="
    out = feed_core.redact(f"Authorization: Basic {basic}")
    assert _no_leak(basic, out)


def test_redact_curl_basic_auth():
    """``curl -u user:pass`` (brief's hard-gate list) — not covered by Hermes' own CLI-flag
    redaction (checked directly), so this module's own pattern handles it."""
    password = "hunter2hunter2"
    out = feed_core.redact(f"curl -u myuser:{password} https://example.com")
    assert _no_leak(password, out)
    out2 = feed_core.redact(f"curl --user myuser:{password} https://example.com")
    assert _no_leak(password, out2)


def test_redact_connection_string_pwd():
    """``Pwd=...;`` connection string (brief's hard-gate list)."""
    password = "s3cretvalue99"
    out = feed_core.redact(f"Server=tcp:myserver;Database=db;Pwd={password};")
    assert _no_leak(password, out)


def test_redact_key_password_and_credential_url():
    key = "sk-" + "e" * 30
    assert _no_leak(key, feed_core.redact(f"set api_key={key} now"))
    password = "hunter2hunter2"
    assert _no_leak(password, feed_core.redact(f"db password={password} connect"))
    assert "user:" not in feed_core.redact(f"https://user:{password}@example.com/path") \
        or _no_leak(password, feed_core.redact(f"https://user:{password}@example.com/path"))


def test_redact_json_secret_and_escaped_json_in_json():
    """JSON ``{"password": "..."}`` and the SAME shape escaped inside a JSON string (brief's
    hard-gate list: "logs hold JSON inside JSON")."""
    password = "s3cret-value-123"
    plain = feed_core.redact(f'{{"password": "{password}"}}')
    assert _no_leak(password, plain)
    escaped = feed_core.redact(f'{{\"password\": \"{password}\"}}')
    assert _no_leak(password, escaped)
    api_key = "k" * 24
    out = feed_core.redact(f'{{"api_key": "{api_key}"}}')
    assert _no_leak(api_key, out)


def test_redact_private_key_block_with_end():
    body = "M" * 40
    block = f"-----BEGIN RSA PRIVATE KEY-----\n{body}\n-----END RSA PRIVATE KEY-----"
    out = feed_core.redact(f"before {block} after")
    assert _no_leak(body, out)
    assert "before " in out and " after" in out


def test_redact_private_key_block_end_line_cut_off():
    """Brief item 2: a private-key block whose END line is cut off (a tail read, or the log
    writer's own size cap, stopped mid-body) must never leak the partial body."""
    body = "N" * 500
    truncated = f"before -----BEGIN RSA PRIVATE KEY-----\n{body}"  # no END line at all
    out = feed_core.redact(truncated)
    assert _no_leak(body, out)
    assert "before" in out


def test_redact_env_var_named_token_or_secret():
    value = "verysecretvalue123"
    out = feed_core.redact(f'SLACK_BOT_TOKEN="{value}"')
    assert _no_leak(value, out)
    value2 = "topvalue123"
    out2 = feed_core.redact(f"MY_SECRET={value2}")
    assert _no_leak(value2, out2)


def test_redact_before_truncation_boundary():
    """A secret split across a later truncation cut must already be gone: redact happens on the
    full text, before any length cap is applied (never the other way around)."""
    secret = "ghp_" + "a" * 36
    padding = "x" * (feed_core.MAX_TERMINAL_OUTPUT - 10) + " "  # real boundary before the token
    text = padding + secret  # the secret straddles where a naive truncate-then-redact would cut
    redacted = feed_core.redact(text)
    capped = redacted[: feed_core.MAX_TERMINAL_OUTPUT]
    assert _no_leak(secret, capped)


def test_redact_non_string_input_never_raises():
    assert feed_core.redact(None) == ""
    assert feed_core.redact(123) == ""


def test_redactor_available_reflects_real_import():
    """The real Hermes redactor loads whenever /opt/hermes exists on this host (the VPS this
    plugin actually runs on always has it) — proven by actually importing it, not assumed. A
    CI/dev machine without /opt/hermes at all (this plugin's test suite is portable) correctly
    reports unavailable instead; `test_redact_fails_closed_without_the_real_redactor` below covers
    that path explicitly."""
    if os.path.isdir("/opt/hermes"):
        assert feed_core.redactor_available() is True
    else:
        assert feed_core.redactor_available() is False


def test_redact_fails_closed_without_the_real_redactor(monkeypatch):
    """Brief item 1: when the real redactor is NOT importable, `build_terminal`/`build_steps` must
    return no terminal output and no step arguments at all — never fall back to trusting this
    module's own smaller pattern set alone for arbitrary tool output."""
    monkeypatch.setattr(feed_core, "_HERMES_REDACT", None)
    assert feed_core.redactor_available() is False
    lines = [
        ("00:00:00", "tool", "-> terminal(cat secrets.txt)"),
        ("00:00:01", "result", 'terminal ok 0.1s: ' + json.dumps({"output": "whatever", "exit_code": 0})),
    ]
    assert feed_core.build_terminal(lines) is None
    steps = feed_core.build_steps([("00:00:00", "tool", "-> read_file(secret-bearing-config.yaml)")])
    assert steps
    assert "secret-bearing-config.yaml" not in steps[-1]["label"]
    assert steps[-1]["label"] == "Read"
    # redact() itself still degrades to its own fallback patterns (best-effort on free text),
    # rather than returning the raw secret unchanged.
    value = "topvalue123"
    assert _no_leak(value, feed_core.redact(f"MY_SECRET={value}"))


# ------------------------------------------------- round 3 item 2: redact() class coverage
#
# Locks in the gap `attack.py` found (18/84 leaking) and the fix: every case below is built by
# concatenation with its own distinct seed/value, never imported from attack.py.

def test_redact_sshpass_both_quoting_styles():
    secret = "sshsecret1234"
    assert _no_leak(secret, feed_core.redact(f"sshpass -p {secret} ssh host"))
    assert _no_leak(secret, feed_core.redact(f"sshpass -p '{secret}' ssh host"))


def test_redact_mysql_family_dash_p_glued():
    secret = "mysqlsecret99"
    assert _no_leak(secret, feed_core.redact(f"mysql -u root -p{secret} db"))
    assert _no_leak(secret, feed_core.redact(f"mysqldump -u root -p{secret} db > out.sql"))
    assert _no_leak(secret, feed_core.redact(f"psql -U admin -p{secret} mydb"))


def test_redact_mysqldump_password_flag_not_confused_with_dash_p():
    """Regression: `_DB_DASH_P_RE`'s bare `-p` once matched INSIDE `--password` (the second `-p`
    of `--password`), replacing the flag itself and leaving the real value after the space
    untouched. A negative lookbehind now keeps it from firing there."""
    secret = "longformsecret7"
    out = feed_core.redact(f"mysqldump --password {secret} db")
    assert _no_leak(secret, out)
    assert "--password" in out or "[redacted]" in out


def test_redact_lftp_comma_password():
    secret = "lftpsecret42"
    assert _no_leak(secret, feed_core.redact(f"lftp -u myuser,{secret} ftp://host"))


def test_redact_htpasswd_trailing_password():
    secret = "htpwsecret7"
    assert _no_leak(secret, feed_core.redact(f"htpasswd -b /etc/pw myuser {secret}"))


def test_redact_cli_long_flag_with_quoted_spaced_value():
    """`--password "value with a space"` — a space-separated long flag whose quoted value itself
    contains whitespace; Hermes' own env-assignment pass stops at the first space and only
    partially masks this if it runs first (checked directly), so this module's own pattern runs
    before Hermes."""
    secret = "spacey value 123"
    assert _no_leak(secret, feed_core.redact(f'--password "{secret}" db'))
    assert _no_leak(secret, feed_core.redact(f"--api-key '{secret}' run"))


def test_redact_bare_assignment_with_quoted_spaced_value():
    secret = "P@ss w0rd!9"
    assert _no_leak(secret, feed_core.redact(f'password="{secret}"'))


def test_redact_cut_off_vendor_prefixes():
    """A log tail that stops mid-token still fully hides the fragment (brief: "a known vendor
    prefix, also with a cut-off rest")."""
    for prefix, body in (("AIza", "cutAIzaBody1"), ("SG.", "cutSGBody12"),
                         ("shpat_", "cutShopBody1"), ("ya29.", "cutGoogBody1")):
        secret = body
        out = feed_core.redact(f"got {prefix}{secret}")
        assert _no_leak(secret, out)


def test_redact_shopify_vendor_token_full():
    token = "shpat_" + "q" * 32
    assert _no_leak(token, feed_core.redact(f"got {token} ok"))


def test_redact_sas_signature_query_param():
    sig = "sassignaturevalue1234567890"
    out = feed_core.redact(f"https://h/b?sv=1&sig={sig}&se=2")
    assert _no_leak(sig, out)


def test_redact_slack_webhook_url():
    secret = "slackwebhookpath123456"
    out = feed_core.redact(f"https://hooks.slack.com/services/T000/B000/{secret}")
    assert _no_leak(secret, out)


def test_redact_password_is_sentence():
    secret = "sentencesecret1"
    out = feed_core.redact(f"the password is {secret} ok")
    assert _no_leak(secret, out)
    assert "the password is" in out   # a normal sentence stays readable around the hidden value


def test_redact_xml_sensitive_element():
    secret = "xmlsecretvalue1"
    out = feed_core.redact(f"<password>{secret}</password>")
    assert _no_leak(secret, out)


def test_redact_passphrase_bare_assignment():
    secret = "passphrasesecret1"
    out = feed_core.redact(f"passphrase={secret}")
    assert _no_leak(secret, out)


def test_redact_pin_json_code_field():
    """OAuth `code` / PKCE `code_verifier` JSON fields (brief: "JSON `code`")."""
    secret = "oauthcodevalue1234567890"
    out = feed_core.redact('{"code": "' + secret + '", "code_verifier": "zz"}')
    assert _no_leak(secret, out)


def test_redact_normal_sentences_stay_readable():
    """The brief's own examples: free text with an innocuous word near "token"/"password" must
    not get mangled into nonsense."""
    assert feed_core.redact("token refresh tests") == "token refresh tests"
    assert feed_core.redact("fix password reset screen") == "fix password reset screen"


# ------------------------------------------------------- round 3 item 1: withhold, don't mask
#
# "attack.py calls redact() only, so it does not prove item 1": this section sends every SHAPE
# attack.py covers through `build_terminal` (as command AND as output) and `build_steps` (as a
# step argument) instead — the actual surface item 1 governs. Every fake secret here is built by
# concatenation (never a literal plausible token in source), distinct values from any other
# script's fixtures, and every assertion checks that no 6-character contiguous slice of the real
# fake secret survives anywhere in the result (the same granularity a determined attacker gets
# from a partial leak) — not just the full value.

def _leaks_any_window(secret, haystack, window=6):
    text = json.dumps(haystack) if not isinstance(haystack, str) else haystack
    if not secret:
        return False
    if len(secret) < window:
        return secret in text
    return any(secret[i:i + window] in text for i in range(len(secret) - window + 1))


def _r(n, label="x", alphabet=None):
    import random
    import string
    alphabet = alphabet or (string.ascii_letters + string.digits)
    rnd = random.Random(f"r3-item1-{label}-{n}")
    return "".join(rnd.choice(alphabet) for _ in range(n))


def _item1_fixtures():
    """``{name: (raw_text, secret, multiline)}`` — every class brief item 1 / attack.py covers,
    built fresh here (not imported from attack.py, not the same seed)."""
    import string
    f = {}
    f["json password"] = ('{"password": "' + _r(16, "json-pw") + '"}', _r(16, "json-pw"), False)
    f["json escaped"] = ('{\\"client_secret\\": \\"' + _r(20, "json-esc") + '\\"}', _r(20, "json-esc"), False)
    f["conn pwd"] = ("Server=x;Uid=sa;Pwd=" + _r(12, "connpwd") + ";Encrypt=true", _r(12, "connpwd"), False)
    f["curl -u"] = ("curl -u admin:" + _r(12, "curlu") + " https://x", _r(12, "curlu"), False)
    f["curl -u glued"] = ("curl -uadmin:" + _r(12, "curluglued") + " https://x", _r(12, "curluglued"), False)
    f["curl --user="] = ("curl --user=admin:" + _r(12, "curluser") + " https://x", _r(12, "curluser"), False)
    f["mysql -p"] = ("mysql -u root -p" + _r(12, "mysqlp") + " db", _r(12, "mysqlp"), False)
    f["sshpass"] = ("sshpass -p " + _r(12, "sshpass1") + " ssh host", _r(12, "sshpass1"), False)
    f["sshpass quoted"] = ("sshpass -p '" + _r(12, "sshpass2") + "' ssh host", _r(12, "sshpass2"), False)
    f["lftp"] = ("lftp -u user," + _r(12, "lftp1") + " ftp://h", _r(12, "lftp1"), False)
    f["htpasswd"] = ("htpasswd -b f user " + _r(12, "htpw"), _r(12, "htpw"), False)
    body = _r(36, "vendorghp")
    f["vendor ghp_"] = ("got ghp_" + body + " ok", body, False)
    body2 = _r(12, "cutAIza")
    f["cut AIza"] = ("got AIza" + body2, body2, False)
    f["sas sig"] = ("https://h/b?sv=1&sig=" + _r(40, "sassig") + "&se=2", _r(40, "sassig"), False)
    f["slack hook"] = ("https://hooks.slack.com/services/T000/B000/" + _r(24, "slackhook"), _r(24, "slackhook"), False)
    f["sentence"] = ("the password is " + _r(12, "sentencepw") + " ok", _r(12, "sentencepw"), False)
    f["xml"] = ("<password>" + _r(12, "xmlpw") + "</password>", _r(12, "xmlpw"), False)
    f["passphrase"] = ("passphrase=" + _r(14, "passphrase1"), _r(14, "passphrase1"), False)
    f["special chars"] = ('password="P@ss w0rd!' + _r(6, "special1") + '"', "P@ss w0rd!" + _r(6, "special1"), False)
    f["pin json"] = ('{"code": "' + _r(43, "pinjson") + '", "code_verifier": "zz"}', _r(43, "pinjson"), False)
    f["privkey cut"] = ("-----BEGIN OPENSSH PRIVATE KEY-----\n" + _r(64, "privkey1"), _r(64, "privkey1"), True)
    return f


def _agent_lines_for_command(raw_command):
    return [("00:00:00", "tool", f"-> terminal({raw_command})")]


def _agent_lines_for_output(raw_output):
    return [
        ("00:00:00", "tool", "-> terminal(whatever)"),
        ("00:00:01", "result", "terminal ok 0.1s: " + json.dumps({"output": raw_output, "exit_code": 0})),
    ]


def _agent_lines_for_step_arg(raw_arg):
    return [("00:00:00", "tool", f"-> read_file({raw_arg})")]


def test_build_terminal_withholds_every_attack_class_as_command():
    for name, (raw, secret, multiline) in _item1_fixtures().items():
        if multiline or "\n" in raw:
            continue   # not a valid single log LINE; covered via output below instead
        term = feed_core.build_terminal(_agent_lines_for_command(raw))
        result = term["command"] if term else ""
        assert not _leaks_any_window(secret, result), f"leaked as command: {name}"


def test_build_terminal_withholds_every_attack_class_as_output():
    for name, (raw, secret, multiline) in _item1_fixtures().items():
        term = feed_core.build_terminal(_agent_lines_for_output(raw))
        result = term["output"] if term else ""
        assert not _leaks_any_window(secret, result), f"leaked as output: {name}"


def test_build_steps_withholds_every_attack_class_as_argument():
    for name, (raw, secret, multiline) in _item1_fixtures().items():
        if multiline or "\n" in raw or ")" in raw:
            continue   # a tool-call line can't carry this shape as a bare argument
        steps = feed_core.build_steps(_agent_lines_for_step_arg(raw))
        label = steps[-1]["label"] if steps else ""
        assert not _leaks_any_window(secret, label), f"leaked as step argument: {name}"


def test_hide_tool_text_hides_private_key_through_end_or_eof():
    body = _r(64, "pkblock")
    block = "-----BEGIN RSA PRIVATE KEY-----\n" + body + "\n-----END RSA PRIVATE KEY-----\nafter"
    out, total, hidden = feed_core.hide_tool_text(block)
    assert not _leaks_any_window(body, out)
    assert "after" in out   # a line past the real END is NOT swept up
    truncated = "before\n-----BEGIN RSA PRIVATE KEY-----\n" + body   # no END line at all
    out2, total2, hidden2 = feed_core.hide_tool_text(truncated)
    assert not _leaks_any_window(body, out2)
    assert "before" in out2


def test_hide_tool_text_hides_the_line_after_an_open_key():
    text = '"password":\n  "' + _r(14, "nextline") + '"'
    out, total, hidden = feed_core.hide_tool_text(text)
    assert not _leaks_any_window(_r(14, "nextline"), out)
    assert hidden >= 2   # the opening line AND the value line both hidden


def test_hide_tool_text_counts_total_and_hidden_lines():
    text = "clean line one\nclean line two\npassword=" + _r(10, "counts1")
    out, total, hidden = feed_core.hide_tool_text(text)
    assert total == 3
    assert hidden == 1
    assert out.splitlines()[0] == "clean line one"
    assert out.splitlines()[1] == "clean line two"
    assert out.splitlines()[2] == feed_core.HIDDEN_LINE


def test_hide_tool_text_opaque_run_allows_hex_sha_and_uuid_and_short_path(monkeypatch):
    sha = "7774197bafbf9103c0ff916dc0ff916dc0ff916d"   # exactly 40 hex chars
    uuid = "550e8400-e29b-41d4-a716-446655440000"
    path = "/opt/data/cache/build2026/output123/result.log"
    for keep in (f"commit {sha}", f"id {uuid}", path):
        out, total, hidden = feed_core.hide_tool_text(keep)
        assert hidden == 0, f"over-hidden: {keep!r}"


def test_hide_tool_text_opaque_run_hides_a_mixed_token_with_no_known_prefix():
    """\"solve the class, not the list\": an opaque 20+ char letters+digits run with NO vendor
    prefix at all must still be hidden (brief item 1's own generic bullet)."""
    token = _r(28, "noprefix")
    out, total, hidden = feed_core.hide_tool_text(f"got {token} ok")
    assert hidden == 1
    assert not _leaks_any_window(token, out)


def test_build_steps_keeps_only_the_verb_when_argument_flagged():
    steps = feed_core.build_steps(_agent_lines_for_step_arg("password=" + _r(10, "stepverb")))
    assert steps[-1]["label"] == "Read"


# ---------------------------------------------------- round 4: allowlist, not denylist (items 1-4)
#
# The user's own correction after the first pass: "a log line needs the form `-> terminal(...)`,
# and a test must first prove that a harmless line is shown, or its zero means nothing." Every
# "0 leaks" assertion below is paired with its own positive control proving the SAME function
# still shows real, harmless content — otherwise hiding everything unconditionally would also
# score "0 leaks" and the assertion would be meaningless.

def test_build_terminal_shows_a_harmless_command_and_output_control(force_redactor):
    """The positive control the brief's own Done line also runs via attack2.py's six \"good\"
    commands — proven here too, against a REAL ``-> terminal(...)`` log line, not a bare string."""
    lines = _agent_lines_for_command("git status --short") + [
        ("00:00:01", "result", json.dumps({"output": "clean tree", "exit_code": 0}))]
    term = feed_core.build_terminal(lines)
    assert term == {"command": "git status --short", "output": "clean tree"}


def test_build_steps_shows_a_harmless_terminal_step_control(force_redactor):
    steps = feed_core.build_steps(_agent_lines_for_command("git status --short"))
    assert steps[-1]["label"] == "Run git status --short"


def test_build_steps_shows_a_harmless_read_step_basename_control(force_redactor):
    steps = feed_core.build_steps([("00:00:00", "tool", "-> read_file(src/HuddleStore.swift)")])
    assert steps[-1]["label"] == "Read HuddleStore.swift"


def test_build_steps_shows_a_harmless_web_step_host_control(force_redactor):
    steps = feed_core.build_steps([("00:00:00", "tool", "-> web_extract(https://example.com/a?x=1)")])
    assert steps[-1]["label"] == "Web example.com"


_GOOD_COMMANDS = ("git status --short", "git push -q origin main", "swift build -c release",
                   "bash Tools/test.sh", "npx hyperframes render . -o 01-hook.mp4",
                   "cd /opt/data/projects/a && git status")
_BAD_COMMANDS = ("cat f", "grep -rn x .", "env", "curl https://x", "some-tool run",
                  "git status && cat f", "swift build; cat f", "swift build | tee f",
                  'bash -c "cat f"', "git status\\ncat f", "git status\ncat f",
                  "ls $(cat f)", "ls `cat f`", "FOO=1 cat f", "bash -c 'rm -rf /'",
                  "node -e \"require('fs').readFileSync('f')\"", "mkdir -p x; cat f")


def test_command_is_harmless_every_good_command_is_true():
    for cmd in _GOOD_COMMANDS:
        assert feed_core.command_is_harmless(cmd), f"should be harmless: {cmd!r}"


def test_command_is_harmless_every_bad_command_is_false():
    for cmd in _BAD_COMMANDS:
        assert not feed_core.command_is_harmless(cmd), f"should NOT be harmless: {cmd!r}"


def test_command_is_harmless_git_mkdir_ls_are_exempt_from_the_short_flag_refusal():
    """\"except for git, mkdir and ls\" — brief item 1's own carve-out (mkdir -p / git log -p /
    git push -u are all routine)."""
    assert feed_core.command_is_harmless("mkdir -p a/b/c")
    assert feed_core.command_is_harmless("git log -p")
    assert feed_core.command_is_harmless("git push -u origin main")
    assert feed_core.command_is_harmless("ls -a")


def test_command_is_harmless_refuses_short_flag_for_other_programs():
    assert not feed_core.command_is_harmless("npm -u run install")
    assert not feed_core.command_is_harmless("npm run install -psomething")


def test_command_is_harmless_node_python_need_a_script_file_never_dash_c():
    assert feed_core.command_is_harmless("node Tools/build.js")
    assert feed_core.command_is_harmless("python3 Tools/build.py")
    assert not feed_core.command_is_harmless("node -e \"1\"")
    assert not feed_core.command_is_harmless("python3 -c \"import os\"")


def test_command_is_harmless_bash_needs_a_tools_script():
    assert feed_core.command_is_harmless("bash Tools/test.sh")
    assert not feed_core.command_is_harmless("bash /tmp/x.sh")
    assert not feed_core.command_is_harmless("bash -c echo hi")


def test_command_segments_none_on_unparseable_or_empty():
    assert feed_core._command_segments("") is None
    assert feed_core._command_segments("   ") is None
    assert feed_core._command_segments("echo 'unterminated") is None   # the log writer cut it


def test_output_is_allowed_second_list_excludes_git_diff_show_log():
    assert feed_core.output_is_allowed("git status")
    assert not feed_core.output_is_allowed("git diff")
    assert not feed_core.output_is_allowed("git show HEAD")
    assert not feed_core.output_is_allowed("git log")


def test_output_is_allowed_excludes_node_python_and_cd():
    assert not feed_core.output_is_allowed("node Tools/x.js")
    assert not feed_core.output_is_allowed("python3 Tools/x.py")


def test_build_terminal_cut_result_json_never_shows_output(force_redactor):
    """Brief items 1/2: \"when the log writer cut the command, treat it as not parsed\" — proven
    here for a cut RESULT line (same principle): a harmless command, truncated result JSON."""
    whole = json.dumps({"output": "clean tree plus extra tail text", "exit_code": 0})
    lines = _agent_lines_for_command("git status --short")[:1] + [("00:00:01", "result", whole[:-10])]
    term = feed_core.build_terminal(lines)
    assert term["output"] == feed_core.OUTPUT_HIDDEN


# -------------------------------------------------------------------------- round 4 item 3: steps

def test_step_label_search_never_shows_the_pattern_only_a_trailing_file(force_redactor):
    steps = feed_core.build_steps(
        [("00:00:00", "tool", "-> search_files(" + _r(10, "secretpattern") + ", src/App.swift)")])
    label = steps[-1]["label"]
    assert "App.swift" in label
    assert not _leaks_any_window(_r(10, "secretpattern"), label)


def test_step_label_search_with_no_trailing_file_shows_only_verb():
    steps = feed_core.build_steps(
        [("00:00:00", "tool", "-> search_files(" + _r(10, "barepattern") + ")")])
    assert steps[-1]["label"] == "Search"


def test_step_label_edit_shows_basename_only_not_full_path(force_redactor):
    steps = feed_core.build_steps(
        [("00:00:00", "tool", "-> patch(/opt/data/projects/secretproj/src/Widget.swift)")])
    assert steps[-1]["label"] == "Edit Widget.swift"
    assert "secretproj" not in steps[-1]["label"]


def test_step_label_agent_kind_never_shows_an_argument():
    steps = feed_core.build_steps(
        [("00:00:00", "tool", "-> delegate_task(" + _r(10, "delegarg") + ")")])
    assert steps[-1]["label"] == "Delegate"


def test_step_label_terminal_kind_uses_the_command_allowlist(force_redactor):
    steps = feed_core.build_steps(_agent_lines_for_command("cat " + _r(10, "catsecret")))
    assert steps[-1]["label"] in ("Run", "Run cat [details hidden]")
    assert not _leaks_any_window(_r(10, "catsecret"), steps[-1]["label"])


# ---------------------------------------------------------------- round 4 item 4: free text wipe

def test_redact_wipes_whole_text_for_opaque_run():
    secret = _r(32, "opaquefreetext")
    out = feed_core.redact(f"using {secret} for the build", replacement="working")
    assert out == "working"
    assert not _leaks_any_window(secret, out)


def test_redact_wipes_whole_text_for_vendor_prefix():
    secret = "ghp_" + _r(36, "vendorfreetext")
    out = feed_core.redact(f"token is {secret}", replacement="PM")
    assert out == "PM"


def test_redact_wipes_whole_text_for_password_tool_with_arguments():
    out = feed_core.redact("sshpass -p " + _r(10, "pwtoolargs") + " ssh host", replacement="done")
    assert out == "done"


def test_redact_bare_password_tool_mention_with_no_arguments_is_not_wiped():
    """\"with arguments\" — a bare tool NAME with nothing after it is an ordinary sentence, not an
    invocation, and must NOT be wiped."""
    out = feed_core.redact("we should look at mysql")
    assert out == "we should look at mysql"


def test_redact_ordinary_sentence_stays():
    assert feed_core.redact("token refresh tests") == "token refresh tests"


def test_redact_default_replacement_is_redacted_bracket():
    secret = _r(30, "defaultreplacement")
    assert feed_core.redact(f"blob {secret} end") == "[redacted]"


# --------------------------------------------- round 4: fresh fixtures (own concatenation, PM's
# attack2.py asserts its own controls and is never imported/edited here)

def _item4_new_tool_fixtures():
    """A SAMPLE of the password-taking CLIs PM's 2nd attack added beyond round 3's own list —
    built fresh here by concatenation, not imported from attack2.py."""
    f = {}
    f["sqlcmd"] = ("sqlcmd -S h -U sa -P " + _r(10, "sqlcmdfx") + " -Q \"select 1\"", _r(10, "sqlcmdfx"))
    f["redis-cli"] = ("redis-cli -h h -a " + _r(10, "rediscli") + " ping", _r(10, "rediscli"))
    f["zip -P"] = ("zip -P " + _r(10, "zipfx") + " a.zip b", _r(10, "zipfx"))
    f["ssh-keygen -N"] = ("ssh-keygen -t ed25519 -N " + _r(10, "sshkeygenfx") + " -f k", _r(10, "sshkeygenfx"))
    f["az login -p"] = ("az login -u bob -p " + _r(10, "azloginfx"), _r(10, "azloginfx"))
    f["dropbox-shaped"] = ("sl." + _r(50, "dropboxfx"), _r(50, "dropboxfx"))
    f["slack-xoxc-shaped"] = ("xoxc-" + _r(40, "xoxcfx"), _r(40, "xoxcfx"))
    return f


def test_build_terminal_new_fixtures_not_leaked_as_command(force_redactor):
    for name, (raw, secret) in _item4_new_tool_fixtures().items():
        term = feed_core.build_terminal(_agent_lines_for_command(raw))
        result = term["command"] if term else ""
        assert not _leaks_any_window(secret, result), f"leaked as command: {name}"


def test_build_terminal_new_fixtures_not_leaked_as_output_of_an_unsafe_command(force_redactor):
    for name, (raw, secret) in _item4_new_tool_fixtures().items():
        lines = [("00:00:00", "tool", "-> terminal(cat f)"),
                 ("00:00:01", "result", json.dumps({"output": raw, "exit_code": 0}))]
        term = feed_core.build_terminal(lines)
        result = term["output"] if term else ""
        assert not _leaks_any_window(secret, result), f"leaked as output: {name}"
        assert result == feed_core.OUTPUT_HIDDEN   # "cat" is never an allowed-output command


def test_build_steps_new_fixtures_not_leaked_as_argument(force_redactor):
    for name, (raw, secret) in _item4_new_tool_fixtures().items():
        if ")" in raw:
            continue   # not a valid bare argument for a tool-call line
        steps = feed_core.build_steps([("00:00:00", "tool", f"-> terminal({raw})")])
        label = steps[-1]["label"] if steps else ""
        assert not _leaks_any_window(secret, label), f"leaked as step argument: {name}"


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
    """Brief item 6: a "## " header that is ITSELF just a lowercase slug ("## agent-huddle",
    never given a nicer display name) is prettified, not used verbatim."""
    reg = tmp_path / "registry.md"
    reg.write_text(REGISTRY_FIXTURE, encoding="utf-8")
    group_id, title = feed_core.project_title_for_channel("C0D017UCTS9", str(reg))
    assert group_id == "agent-huddle"
    assert title == "Agent Huddle"


def test_registry_section_title_already_human_wins_over_prettify(tmp_path):
    """A header that is NOT itself a bare LOWERCASE slug (already has real casing) is used
    verbatim — only the all-lowercase slug-like case gets prettified."""
    reg = tmp_path / "registry.md"
    reg.write_text(
        "- C0X \u2192 myproj (#myproj)\n\n## MyProj\n- Status: active\n",
        encoding="utf-8")
    group_id, title = feed_core.project_title_for_channel("C0X", str(reg))
    assert title == "MyProj"


def test_registry_unmatched_channel_returns_empty_marker(tmp_path):
    reg = tmp_path / "registry.md"
    reg.write_text(REGISTRY_FIXTURE, encoding="utf-8")
    group_id, title = feed_core.project_title_for_channel("C0UNKNOWN", str(reg))
    assert (group_id, title) == ("", "")


def test_registry_no_project_channel_hash_slug_strips_leading_hash(tmp_path):
    """Brief item 6, the real root cause: a "no project" channel's own registry entry is
    sometimes just "#channel-name" ("C0X \u2192 #brainstorming (executive, no project)"), which
    without stripping produced a group id AND title that both kept the raw "#"."""
    reg = tmp_path / "registry.md"
    reg.write_text("- C0X \u2192 #brainstorming (executive, no project)\n", encoding="utf-8")
    group_id, title = feed_core.project_title_for_channel("C0X", str(reg))
    assert group_id == "brainstorming"
    assert title == "Brainstorming"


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


def test_channel_name_fallback_strips_leading_hash(tmp_path):
    """Brief item 6: real data holds a chat name with its own leading '#'; stripped so it never
    shows up doubled or bare in a group title."""
    sessions = tmp_path / "sessions.json"
    key = "agent:main:slack:group:T0:C0X:123.456"
    sessions.write_text(json.dumps({key: {"origin": {"chat_name": "#brainstorming"}}}), encoding="utf-8")
    assert feed_core.channel_name_fallback(key, "C0X", str(sessions)) == "brainstorming"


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


def test_build_steps_kind_and_label_and_cap(force_redactor):
    lines = feed_core._parse_log_lines(SAMPLE_LOG)
    steps = feed_core.build_steps(lines)
    kinds = [s["kind"] for s in steps]
    assert kinds == ["terminal", "read", "edit"]
    assert steps[1]["label"] == "Read handoff.md"   # path reduced to basename
    assert steps[-1]["state"] == "running"
    assert steps[0]["state"] == "done"


def test_build_steps_last_step_state_matches_agent_state():
    """Brief item 3: a finished agent's checklist must say so, not always claim 'running'."""
    lines = feed_core._parse_log_lines(SAMPLE_LOG)
    assert feed_core.build_steps(lines, state="working")[-1]["state"] == "running"
    assert feed_core.build_steps(lines, state="done")[-1]["state"] == "done"
    assert feed_core.build_steps(lines, state="idle")[-1]["state"] == "done"
    assert feed_core.build_steps(lines, state="failed")[-1]["state"] == "failed"
    # every OTHER step stays "done" regardless — only the last one reflects overall state.
    done_steps = feed_core.build_steps(lines, state="failed")
    assert all(s["state"] == "done" for s in done_steps[:-1])


def test_build_steps_caps_at_twelve(force_redactor):
    lines = []
    for i in range(20):
        lines.append((f"00:00:{i:02d}", "tool", f"-> read_file(file{i}.txt)"))
    steps = feed_core.build_steps(lines)
    assert len(steps) == feed_core.MAX_STEPS
    assert steps[-1]["label"] == "Read file19.txt"


def test_build_terminal_pairs_command_and_output(force_redactor):
    lines = feed_core._parse_log_lines(SAMPLE_LOG)
    term = feed_core.build_terminal(lines)
    assert term == {"command": "git status --short", "output": "clean tree"}


def test_build_terminal_none_when_no_terminal_call():
    lines = feed_core._parse_log_lines(SAMPLE_LOG.replace("terminal(", "notterminal("))
    assert feed_core.build_terminal(lines) is None


def test_build_terminal_redacts_and_caps_output(force_redactor):
    secret_body = "b" * 40
    long_secret_output = "x" * 10 + " ghp_" + secret_body + " " + "y" * 3000
    lines = [
        ("00:00:00", "tool", "-> terminal(cat secrets.txt)"),
        ("00:00:01", "result",
         'terminal ok 0.1s: ' + json.dumps({"output": long_secret_output, "exit_code": 0})),
    ]
    term = feed_core.build_terminal(lines)
    # Hermes' own redactor keeps a short head/tail of a bare vendor-prefixed token for
    # debuggability ("ghp_bb...bbbb"); the real assertion is that the random SECRET BODY beyond
    # that public prefix is gone, not that the "ghp_" text itself disappears.
    assert secret_body not in term["output"]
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


# ---------------------------------------------------------------------- pm state / session_id / titles

def test_pm_state_working_from_running_delegation():
    """Brief item 4: a running delegation always counts as working, whatever the last progress
    percent was — and working_since is the delegation's own stable dispatched_at, not `now`."""
    now = time.time()
    state, since = feed_core.pm_state_and_working_since(
        has_running_delegation=True, earliest_running_dispatched_at=now - 500,
        last_activity_at=now - 9999, now=now, last_percent=100)
    assert state == "working"
    assert since == now - 500


def test_pm_state_working_from_recent_activity_only():
    """No running delegation, but activity inside the 5-minute window still counts as working."""
    now = time.time()
    state, since = feed_core.pm_state_and_working_since(
        has_running_delegation=False, earliest_running_dispatched_at=None,
        last_activity_at=now - 60, now=now, last_percent=None)
    assert state == "working"
    assert since == now - 60


def test_pm_state_working_since_prefers_latest_user_message_over_last_activity():
    """Brief item 4 fix: without a running delegation, working_since is the start of the CURRENT
    TURN — the session's own latest `user` message — not `last_activity_at`, which moves on every
    step and made a row Johnny crossed off mentally come back again and again."""
    now = time.time()
    state, since = feed_core.pm_state_and_working_since(
        has_running_delegation=False, earliest_running_dispatched_at=None,
        last_activity_at=now - 10, latest_user_message_at=now - 200,
        now=now, last_percent=None)
    assert state == "working"
    assert since == now - 200   # NOT last_activity_at


def test_pm_state_working_since_falls_back_without_a_user_message_timestamp():
    now = time.time()
    state, since = feed_core.pm_state_and_working_since(
        has_running_delegation=False, earliest_running_dispatched_at=None,
        last_activity_at=now - 10, latest_user_message_at=None,
        now=now, last_percent=None)
    assert since == now - 10


def test_pm_state_working_since_running_delegation_uses_earliest_not_latest():
    """\"A second delegation in the same turn does not move it back or forward\" — the running
    branch already used the EARLIEST running dispatch, unaffected by this fix."""
    now = time.time()
    state, since = feed_core.pm_state_and_working_since(
        has_running_delegation=True, earliest_running_dispatched_at=now - 500,
        last_activity_at=now - 1, latest_user_message_at=now - 1,
        now=now, last_percent=None)
    assert since == now - 500


def test_pm_progress_latest_user_message_stable_across_steps_moves_on_new_message(tmp_path):
    """Brief item 4's own test: activity moves on, the value does not; a NEW user message moves
    it."""
    now = time.time()
    db_path = tmp_path / "turn.db"
    con = sqlite3.connect(str(db_path))
    con.execute("CREATE TABLE sessions (id TEXT PRIMARY KEY, display_name TEXT, "
                "last_activity_at REAL, source TEXT)")
    con.execute("INSERT INTO sessions VALUES (?,?,?,?)", ("s1", "x", now - 1, "slack"))
    con.execute("CREATE TABLE messages (id INTEGER PRIMARY KEY, session_id TEXT, role TEXT, "
                "content TEXT, timestamp REAL)")
    con.executemany("INSERT INTO messages VALUES (?,?,?,?,?)", [
        (1, "s1", "user", "do the thing", now - 300),
        (2, "s1", "assistant", "working on it", now - 250),
        (3, "s1", "tool", "ran a command", now - 200),
        (4, "s1", "assistant", "still going", now - 10),
    ])
    con.commit()
    con.close()
    info = feed_core.pm_progress(str(db_path), "s1")
    assert info["latest_user_message_at"] == now - 300   # NOT moved by the later assistant/tool rows
    assert info["last_activity_at"] == now - 1            # (that field DOES move — different signal)

    con = sqlite3.connect(str(db_path))
    con.execute("INSERT INTO messages VALUES (?,?,?,?,?)", (5, "s1", "user", "a new ask", now - 5))
    con.commit()
    con.close()
    info2 = feed_core.pm_progress(str(db_path), "s1")
    assert info2["latest_user_message_at"] == now - 5   # a genuinely NEW user message moves it


def test_pm_state_not_working_just_because_a_progress_line_exists():
    """Brief item 4's own example: a PM whose last PROGRESS line was 48 minutes ago must NOT read
    'working' just because a PROGRESS line exists — only recent activity or a live delegation do."""
    now = time.time()
    state, since = feed_core.pm_state_and_working_since(
        has_running_delegation=False, earliest_running_dispatched_at=None,
        last_activity_at=now - 48 * 60, now=now, last_percent=100)
    assert state == "done"
    assert since is None


def test_pm_state_idle_when_not_finished_and_not_recent():
    now = time.time()
    state, since = feed_core.pm_state_and_working_since(
        has_running_delegation=False, earliest_running_dispatched_at=None,
        last_activity_at=now - 3600, now=now, last_percent=55)
    assert state == "idle"
    assert since is None


def test_pm_title_is_bare_pm_not_raw_session_name():
    """Round 3 item 5 supersedes round 2's "<project> PM": the group header already names the
    project, so the PM row's own title is just "PM" (never a raw session name)."""
    assert feed_core.pm_title("Agent Huddle") == "PM"
    assert feed_core.pm_title("") == "PM"


def _pm_agent(title="PM", session_title=None, updated_at=0.0):
    return {"role": "pm", "title": title, "_session_title": session_title, "updated_at": updated_at}


def test_dedupe_pm_titles_single_pm_is_always_bare_pm():
    agents = [_pm_agent(updated_at=100), {"role": "developer", "title": "x", "updated_at": 50}]
    feed_core._dedupe_pm_titles_in_group(agents)
    assert agents[0]["title"] == "PM"
    assert "_session_title" not in agents[0]


def test_dedupe_pm_titles_newest_keeps_pm_others_get_session_title():
    """Brief item 5: several PMs in one group — the newest is "PM", the others get their own
    session title (already redacted), cut to 40 characters."""
    long_title = "x" * 60
    agents = [
        _pm_agent(session_title="older session", updated_at=10),
        _pm_agent(session_title=long_title, updated_at=20),
        _pm_agent(session_title=None, updated_at=5),   # no session title at all
        _pm_agent(session_title="newest one", updated_at=99),
    ]
    feed_core._dedupe_pm_titles_in_group(agents)
    assert agents[3]["title"] == "PM"              # the newest (updated_at=99)
    assert agents[0]["title"] == "older session"
    assert agents[1]["title"] == long_title[:40]
    assert len(agents[1]["title"]) == 40
    assert agents[2]["title"].startswith("PM \u00b7 ")   # no session title at all -> "PM · n"
    assert all("_session_title" not in a for a in agents)   # the scratch field never survives


def test_dedupe_pm_titles_ignores_non_pm_rows():
    agents = [_pm_agent(updated_at=10), {"role": "developer", "title": "dev", "updated_at": 999}]
    feed_core._dedupe_pm_titles_in_group(agents)
    assert agents[0]["title"] == "PM"
    assert agents[1]["title"] == "dev"   # untouched


def test_group_sort_key_working_first_then_newest_activity_then_id():
    working = {"id": "b", "agents": [{"state": "working", "updated_at": 1}]}
    idle_recent = {"id": "a", "agents": [{"state": "idle", "updated_at": 500}]}
    idle_old = {"id": "c", "agents": [{"state": "idle", "updated_at": 10}]}
    ordered = sorted([idle_old, idle_recent, working], key=feed_core._group_sort_key)
    assert [g["id"] for g in ordered] == ["b", "a", "c"]   # working first, then newest, then id


def test_group_sort_key_ties_broken_by_id():
    g1 = {"id": "zeta", "agents": [{"state": "idle", "updated_at": 100}]}
    g2 = {"id": "alpha", "agents": [{"state": "idle", "updated_at": 100}]}
    ordered = sorted([g1, g2], key=feed_core._group_sort_key)
    assert [g["id"] for g in ordered] == ["alpha", "zeta"]


def _lineage_state_db(tmp_path, rows):
    """A minimal real `sessions` table (round-2 columns only) for compression_lineage_root tests."""
    db_path = tmp_path / "lineage.db"
    con = sqlite3.connect(str(db_path))
    con.execute("""CREATE TABLE sessions (
        id TEXT PRIMARY KEY, parent_session_id TEXT, model_config TEXT, end_reason TEXT,
        source TEXT)""")
    con.executemany("INSERT INTO sessions VALUES (?,?,?,?,?)", rows)
    con.commit()
    con.close()
    return str(db_path)


def test_compression_lineage_root_walks_up_continuation_chain(tmp_path):
    """Brief item 6: a compressed session's id is not what `session.resume` accepts — the root of
    its compression lineage is, mirroring the gateway's own `logical_owner`/
    `get_compression_lineage` (ported read-only, see feed_core.py's own docstring citations)."""
    db = _lineage_state_db(tmp_path, [
        ("root-1", None, None, "compression", "slack"),
        ("mid-2", "root-1", None, "compression", "slack"),
        ("tip-3", "mid-2", None, None, "slack"),
    ])
    assert feed_core.compression_lineage_root(db, "tip-3") == "root-1"
    assert feed_core.compression_lineage_root(db, "mid-2") == "root-1"
    assert feed_core.compression_lineage_root(db, "root-1") == "root-1"


def test_compression_lineage_root_stops_at_a_branch_or_delegate_fork(tmp_path):
    """A `_branched_from`/`_delegate_from` child is its OWN conversation, not a continuation."""
    db = _lineage_state_db(tmp_path, [
        ("root-1", None, None, "compression", "slack"),
        ("branch-2", "root-1", json.dumps({"_branched_from": "root-1"}), None, "slack"),
    ])
    assert feed_core.compression_lineage_root(db, "branch-2") == "branch-2"


def test_compression_lineage_root_degrades_on_missing_row_or_schema(tmp_path):
    db = _lineage_state_db(tmp_path, [("solo", None, None, None, "slack")])
    assert feed_core.compression_lineage_root(db, "never-seen") == "never-seen"
    assert feed_core.compression_lineage_root(str(tmp_path / "nope.db"), "x") == "x"


def test_pm_session_id_only_for_slack_source(tmp_path):
    """Brief item 6: null for every source other than \"slack\" — local/cron/CLI/webhook/etc."""
    db = _lineage_state_db(tmp_path, [("sess-1", None, None, None, "slack")])
    assert feed_core.pm_session_id(db, "sess-1", "slack") == "sess-1"
    assert feed_core.pm_session_id(db, "sess-1", "cli") is None
    assert feed_core.pm_session_id(db, "sess-1", "cron") is None
    assert feed_core.pm_session_id(db, None, "slack") is None


def test_read_slack_channel_sessions_filters_platform_and_window(tmp_path):
    """Brief item 5: only `source == 'slack'` channel (not DM) sessions active in the last 24h —
    skips cron/local/CLI (by source) and stale/DM rows."""
    now = time.time()
    db_path = tmp_path / "state.db"
    con = sqlite3.connect(str(db_path))
    con.execute("""CREATE TABLE sessions (
        id TEXT PRIMARY KEY, chat_id TEXT, chat_type TEXT, origin_json TEXT,
        last_activity_at REAL, source TEXT)""")
    con.executemany("INSERT INTO sessions VALUES (?,?,?,?,?,?)", [
        ("slack-fresh", "C1", "group", json.dumps({"chat_name": "my-project"}), now - 60, "slack"),
        ("slack-stale", "C2", "group", None, now - 48 * 3600, "slack"),       # too old
        ("slack-dm", "C3", "dm", None, now - 60, "slack"),                    # a DM, not a channel
        ("cron-job", "C4", "group", None, now - 60, "cron"),                  # skip: not slack
    ])
    con.commit()
    con.close()
    out = feed_core.read_slack_channel_sessions(str(db_path), now)
    assert [s["session_id"] for s in out] == ["slack-fresh"]
    assert out[0]["channel"] == "C1"
    assert out[0]["chat_name"] == "my-project"


def test_final_document_scrub_blanks_leaves_hermes_still_flags(monkeypatch):
    """Brief's 'Done' bar: a final per-leaf safety net blanks anything Hermes' own redactor would
    still change on a direct re-scan, rather than ever return it (observed for real against this
    box's live data: per-field redact() can still miss something a later Hermes call alone finds)."""
    def fake_hermes(text, force=False):
        return "CHANGED" if text == "still-flagged-value" else text
    monkeypatch.setattr(feed_core, "_HERMES_REDACT", fake_hermes)
    feed = {
        "groups": [{
            "title": "fine",
            "agents": [{"title": "still-flagged-value", "status_line": "also fine", "nested": {
                "deep": "still-flagged-value"}}],
        }],
        "generated_at": 123.0,
    }
    out = feed_core._final_document_scrub(feed)
    assert out["groups"][0]["title"] == "fine"
    assert out["groups"][0]["agents"][0]["status_line"] == "also fine"
    assert out["groups"][0]["agents"][0]["title"] == "[redacted]"
    assert out["groups"][0]["agents"][0]["nested"]["deep"] == "[redacted]"
    assert out["generated_at"] == 123.0   # non-string leaves pass through untouched


def test_final_document_scrub_noop_without_hermes(monkeypatch):
    monkeypatch.setattr(feed_core, "_HERMES_REDACT", None)
    feed = {"a": "whatever"}
    assert feed_core._final_document_scrub(feed) is feed


# ---------------------------------------------------------------------------------- end to end

def _session(session_id, display_name=None, last_activity_at=None, *, source="slack",
             parent_session_id=None, model_config=None, end_reason=None,
             chat_id=None, chat_type="group", origin_json=None):
    """One `sessions` row, keyword-friendly — the real table has far more columns than this
    fixture needs; only the ones round-2 code actually reads are modeled."""
    return (session_id, display_name, last_activity_at, source, parent_session_id,
            model_config, end_reason, chat_id, chat_type, origin_json)


def _make_state_db(path, delegations, sessions=(), messages=()):
    con = sqlite3.connect(path)
    con.execute("""CREATE TABLE async_delegations (
        delegation_id TEXT PRIMARY KEY, origin_session TEXT, parent_session_id TEXT,
        state TEXT, dispatched_at REAL, completed_at REAL, updated_at REAL)""")
    con.execute("""CREATE TABLE sessions (
        id TEXT PRIMARY KEY, display_name TEXT, last_activity_at REAL, source TEXT,
        parent_session_id TEXT, model_config TEXT, end_reason TEXT,
        chat_id TEXT, chat_type TEXT, origin_json TEXT)""")
    con.execute("""CREATE TABLE messages (
        id INTEGER PRIMARY KEY, session_id TEXT, role TEXT, content TEXT, timestamp REAL)""")
    con.executemany(
        "INSERT INTO async_delegations VALUES (?,?,?,?,?,?,?)", delegations)
    con.executemany("INSERT INTO sessions VALUES (?,?,?,?,?,?,?,?,?,?)", sessions)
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


def test_build_agent_from_task_reduces_free_text_without_the_real_redactor(tmp_path, monkeypatch):
    """Brief round 3 item 3: without the real Hermes redactor, free text (goal/title, status
    line, progress label) reduces to state words and a percent — never the text itself, the
    same hard-gate principle terminal/step content already uses."""
    monkeypatch.setattr(feed_core, "_HERMES_REDACT", None)
    assert feed_core.redactor_available() is False
    deleg_root = tmp_path / "deleg"
    _make_delegation(deleg_root, "deleg_x", "2026-12-25 12:42:21",
                      "Build lane `server` (sensitive goal text) first.")
    manifest = feed_core._read_json(str(deleg_root / "deleg_x" / "manifest.json"))
    task = manifest["tasks"][0]
    agent = feed_core.build_agent_from_task(
        "deleg_x", 0, task, "g1", manifest["started"], str(deleg_root), time.time())
    assert "sensitive goal text" not in agent["title"]
    assert "server" not in agent["title"]   # the lane-id form of the title is also gone
    assert agent["title"] in ("working", "idle", "done", "failed") or agent["title"].split()[0] in (
        "working", "idle", "done", "failed")
    if agent["progress"] is not None:
        assert agent["progress"]["label"] is None


def test_build_feed_end_to_end(tmp_path, force_redactor):
    now = time.time()
    deleg_root = tmp_path / "deleg"
    _make_delegation(deleg_root, "deleg_x", "2026-12-25 12:42:21",
                      "Build lane `server` (read-only team feed plugin). first.")
    db_path = tmp_path / "state.db"
    _make_state_db(
        str(db_path),
        delegations=[("deleg_x", "agent:main:slack:group:T0:C0HUD:111.222",
                      "sess-pm-1", "running", now - 10, None, now - 1)],
        sessions=[_session("sess-pm-1", "Johnny5", now - 1, chat_id="C0HUD")],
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
    pm = group["agents"][0]
    assert pm["title"] == "PM"   # brief item 5: a sole PM always reads just "PM"
    assert pm["session_id"] == "sess-pm-1"   # brief item 6: source == "slack", no fork/lineage
    worker = next(a for a in group["agents"] if a["role"] == "developer")
    assert worker["title"] == "server"
    assert worker["requests"] == []
    assert worker["session_id"] is None   # brief item 6: never set on a member row
    assert worker["steps"] and worker["steps"][0]["kind"] == "terminal"


def test_build_feed_pm_without_subagents_gets_a_group_and_row(tmp_path):
    """Brief item 5: a Slack channel session active in the last 24h gets a group and a PM row
    even when it never delegated at all ("PMs without subagents are missing")."""
    now = time.time()
    db_path = tmp_path / "state.db"
    _make_state_db(
        str(db_path), delegations=[],
        sessions=[_session("sess-solo-1", "whatever chat got auto-titled", now - 30,
                            chat_id="C0SOLO",
                            origin_json=json.dumps({"chat_name": "solo-project"}))],
        messages=[(1, "sess-solo-1", "assistant", "PROGRESS: 20% \u2014 reading the brief", now - 20)],
    )
    registry = tmp_path / "registry.md"
    registry.write_text("", encoding="utf-8")
    sessions_json = tmp_path / "sessions.json"
    sessions_json.write_text("{}", encoding="utf-8")

    feed = feed_core.build_feed(roots={
        "delegation_root": str(tmp_path / "deleg"), "state_db": str(db_path),
        "registry_path": str(registry), "sessions_json": str(sessions_json),
        "harness_runs_root": str(tmp_path / "runs"), "progress_root": str(tmp_path / "progress"),
    }, now=now)

    assert len(feed["groups"]) == 1
    group = feed["groups"][0]
    assert group["title"] == "solo-project"
    assert len(group["agents"]) == 1
    pm = group["agents"][0]
    assert pm["role"] == "pm"
    assert pm["title"] == "PM"     # brief item 5: a sole PM always reads just "PM"
    assert pm["session_id"] == "sess-solo-1"
    assert pm["state"] == "working"             # activity 20s ago is inside the 5-minute window


def test_build_feed_older_finished_batch_drops_but_keeps_still_running(tmp_path, force_redactor):
    """Brief item 8: keep the newest delegation batch of a PM plus anything still running; an
    older, now-finished batch's OTHER members drop out."""
    import datetime
    now = time.time()
    deleg_root = tmp_path / "deleg"
    _make_delegation(deleg_root, "deleg_old_done", "2026-12-25 12:42:21",
                      "Build lane `alpha` first.", status="completed")
    _make_delegation(deleg_root, "deleg_new", "2026-12-25 12:42:21",
                      "Build lane `gamma` first.", status="running")
    # "beta" needs its OWN recent log (never SAMPLE_LOG's baked-in time-of-day) so its task state
    # is genuinely "working" right now — proving the BATCH rule keeps it, not a staleness fluke.
    recent_dt = datetime.datetime.fromtimestamp(now - 5, tz=datetime.timezone.utc)
    recent_started = recent_dt.strftime("%Y-%m-%d %H:%M:%S")
    beta_dir = deleg_root / "deleg_old_running"
    beta_dir.mkdir(parents=True)
    (beta_dir / "manifest.json").write_text(json.dumps({
        "delegation_id": "deleg_old_running", "started": recent_started, "task_count": 1,
        "tasks": [{"index": 0, "goal": "Build lane `beta` first.",
                   "log": str(beta_dir / "task-0.log"), "status": "running"}],
    }), encoding="utf-8")
    (beta_dir / "task-0.log").write_text(
        f"{recent_started.split(' ')[1]} tool     | -> terminal(echo still going)\n",
        encoding="utf-8")

    db_path = tmp_path / "state.db"
    _make_state_db(
        str(db_path),
        delegations=[
            ("deleg_old_done", "agent:main:slack:group:T0:C0HUD:1.1", "pm-x",
             "completed", now - 1000, now - 900, now - 900),
            ("deleg_old_running", "agent:main:slack:group:T0:C0HUD:1.1", "pm-x",
             "running", now - 800, None, now - 1),
            ("deleg_new", "agent:main:slack:group:T0:C0HUD:1.1", "pm-x",
             "running", now - 10, None, now - 1),
        ],
        sessions=[_session("pm-x", "Johnny5", now - 1, chat_id="C0HUD")],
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

    assert len(feed["groups"]) == 1
    titles = {a["title"] for a in feed["groups"][0]["agents"] if a["role"] == "developer"}
    # alpha (older batch, finished) dropped; beta (older batch, STILL running) and gamma (the
    # newest batch) kept.
    assert titles == {"beta", "gamma"}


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
    no mounted router). Reports counts/timing/group titles only — never log content. Also the
    brief's "Done" scan: run Hermes' OWN redactor over the complete feed JSON and assert it
    changes NOTHING — if it finds something, this module's own redaction missed it, which is a
    hard-gate failure, not a soft warning. Reports changed/unchanged only, never the content.
    Round 3's own ask: "report how many of the real terminal lines and steps are hidden, as
    counts" — `stats` tallies this as a side channel, counts only, never content."""
    if not os.path.isdir("/opt/data/cache/delegation/live"):
        return  # this box has no real delegation cache: nothing to prove here
    stats: dict = {}
    started = time.perf_counter()
    feed = feed_core.build_feed(stats=stats)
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
    print(f"real /opt/data: terminal lines "
          f"{stats.get('terminal_lines_hidden', 0)} hidden of {stats.get('terminal_lines_total', 0)} total; "
          f"steps {stats.get('steps_hidden', 0)} hidden of {stats.get('steps_total', 0)} total")
    cmd_total = stats.get("commands_total", 0)
    cmd_shown = stats.get("commands_shown", 0)
    out_total = stats.get("output_blocks_total", 0)
    out_shown = stats.get("output_blocks_shown", 0)
    steps_total = stats.get("steps_total", 0)
    steps_shown = steps_total - stats.get("steps_hidden", 0)
    print(f"real /opt/data (brief item 5 counts): commands {cmd_shown} shown / "
          f"{cmd_total - cmd_shown} hidden of {cmd_total}; output blocks {out_shown} shown / "
          f"{out_total - out_shown} hidden of {out_total}; steps {steps_shown} shown / "
          f"{steps_total - steps_shown} hidden of {steps_total}")

    body = json.dumps(feed, sort_keys=True)
    if feed_core.redactor_available():
        rescanned = feed_core._HERMES_REDACT(body, force=True)
        unchanged = rescanned == body
        print(f"real /opt/data: Hermes re-scan of the full feed JSON: "
              + ("unchanged" if unchanged else "CHANGED"))
        assert unchanged, (
            "Hermes' own redactor found something in the already-redacted feed JSON that this "
            "module's own redaction missed (content withheld — never log/print it, see "
            "Server/huddle/README.md's round-2 redaction section)."
        )
    assert elapsed < 2.0
