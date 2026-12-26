# Handoff — Agent Huddle

> Task log. EVERY commit must add an entry to this file (team rule #1; the pre-commit hook enforces it). Add entries — never rewrite old ones.
> New agents: read this top-to-bottom, plus MEMORY.md, before touching code. Current state = the newest entry.
> Order: newest entry first, directly under "## Log".

## Project overview
- **Goal:** A native macOS corner widget named Agent Huddle that shows Johnny's Hermes dev team (PMs and all team members, running on the VPS), what each is doing and how far, and lets him answer questions and allow/deny in place. Looks and behaves like his reference video.
- **Stack:** Swift 5 / SwiftUI + AppKit (macOS 14+), generated Xcode project, Core as a Swift package tested on Linux; a read-only Hermes dashboard plugin (Python/FastAPI) on the VPS as the team feed.
- **How to run / test:** MEMORY.md → "Environment & how-to" (agents); RUN_LOCAL.md (Johnny's Mac)

## Log

## 2026-12-25 23:05 — server lane round 5 item 6: README rewritten to ~10 lines, confirms terminal:null
- What changed: round 4's README section (allowlist tables, what to add) is fully obsolete now
  that round 5 deletes the mechanism it described; replaced with a ~10-line round 5 section
  (`command_label`/`output_label`/`_step_label`, how to add a program, what's left). Round 3's
  section trimmed to its still-true part (`redact()` pattern extensions, attack.py 0/84) with a
  pointer to `handoff.md` for the deleted withhold-mechanism history. Fixed round 2's stale
  "Fail closed" bullet in place (claimed `build_terminal`/`build_steps` "no longer depend on
  pattern-masking" — now neither depends on Hermes AT ALL, a stronger and different claim).
  Confirmed item 6b: `docs/design/feed-contract.md` already types `terminal: TerminalSnapshot?`
  (nullable) with a `"terminal": null` example in its own sample payload — no change needed.
- Current state: `bash Tools/test-server.sh` 115/115 green, docs match the code.
- Next steps: `harness verify server`, CI on the final SHA, real-box counts confirmed, `done`.
- Blockers: none.

## 2026-12-25 22:40 — server lane round 5 items 1-5: constant labels, no copied text
- What changed: PM's 3rd attack (attack3.py) found secrets still passing as ARGUMENTS of an
  allowed command (18/38) and in the OUTPUT of allowed tools — round 4's allowlist gate still
  COPIED the recognized command/output text through once a gate passed, and any gate built from
  rules (not a fixed enumeration) always has a shape nobody excluded. The PM ends the filtering:
  the feed no longer copies ANY character of a command or its output. This round mostly deletes
  code: both allowlists, the segment-rule functions, `hide_tool_text`, `HIDDEN_LINE`/
  `OUTPUT_HIDDEN`, their tests and stats are gone. `redact()`, `_free_text_should_wipe`, and
  `_final_document_scrub` stay (unchanged).
  - **Item 1**: `command_label(raw) -> Optional[str]` — recognizes a known command shape and
    returns ONLY a constant string from a fixed table (git subcommands, swift/swiftc/xcodebuild,
    dotnet/npm family/npx subcommands, pytest/ffmpeg/ffprobe, harness subcommands, 3 exact
    `bash Tools/*.sh` names) — never a piece of the input, recognized or not. Splitting (on `&&`,
    single `&`, `||`, `|`, `|&`, `;`, `#`, `\r`, a real or literal `\n` — per the user's own
    correction, "good enough to pick a constant", not a real shell parser) only decides WHICH
    table entry matched; an unrecognized piece (a leading `cd`, a secret standing in for a
    program name, a path-disguised program, an env assignment, …) is silently skipped, its own
    content never examined beyond "does it match a known shape". For a chain, the label is the
    first RECOGNIZED piece (per the user's own correction) — not "a leading cd, then the very
    next piece" as originally drafted.
  - **Item 2**: `output_label(label, raw_output)` — `""` unless `label` is one of a fixed set of
    test/build/render labels AND a known result pattern is found in the raw output; then a line
    built ONLY from that pattern's own (<=5 digit) integers, in this module's own words
    (`"N passed, M failed"`, `"Build succeeded"`/`"Build failed"`, `"rendering frame N/M"`).
  - **Item 3**: `_step_label` — terminal reuses `command_label`; read/edit show a base name only
    when its extension is on a fixed list (swift/py/ts/tsx/js/html/css/scss/md/json/yml/cs/kt/xml/
    sh/txt/glsl/plist/png/jpg/mp4) and it passes the present per-line rule, else `"Read a file"`/
    `"Edit a file"`; search is always `"Search the code"` (no argument inspection at all now);
    web is `"Search the web"`/`"Read a page"` by tool, never a host; everything else is a fixed
    phrase per kind (`"Delegate a task"`/`"Call a tool"`). Nothing here depends on Hermes
    anymore — every result is a table constant/fixed phrase/allowed-extension base name, so
    `build_terminal`/`build_steps` no longer gate on `redactor_available()` at all (verified:
    identical results with Hermes blocked, new test added).
  - **Item 4**: unchanged (kept per the brief).
  - **Item 5**: `stats` now carries `commands_total`/`commands_labelled` only (the old
    line/shown-block counters are gone with the mechanism they measured).
  - Property test added (`test_property_*`, 3 tests): for commands/outputs/step arguments with
    random words mixed in, every string in `terminal`/`steps` is built only from table constants,
    a fixed phrase, <=5-digit numbers, or an allowed file name.
  - 60+ new/updated tests; net test count 104 (was 132 — this round deletes far more tests than
    it adds, matching "this round mostly deletes code").
- Current state: `bash Tools/test-server.sh` 115/115 green (with AND without Hermes — verified
  both before pushing). `attack.py` 0/84 both interpreters. `attack2.py`/`attack3.py` seeds
  41-45: 0 for EVERY line in both files (command/output/"output after build (info)"/cut output/
  step/attack3's 4 categories), all attack2 controls "ok". Real `/opt/data`: 6 groups ~0.11s,
  commands 10 labelled / 35 unlabelled of 45, Hermes re-scan of the full feed JSON unchanged.
- Next steps: item 6 (README, <=10 lines), contract confirmation (item 6b), then the full Done
  checklist (harness verify, CI, board).
- Blockers: none.

## 2026-12-25 21:50 — server lane round 4 items 1-5: allowlist, not denylist
- What changed: PM's own 2nd attack (attack2.py) found 25-29/67 new shapes still leaking through
  round 3's per-line DENYLIST for terminal/steps. The rule is turned around:
  - **Item 1 (command allowlist)**: `command_is_harmless`/`build_command_display` — `shlex`
    (punctuation-aware) splits a raw command into segments at `&&`/`||`/`;`/`|`/newline (real or
    literal `\n`); EVERY segment's own program must be on a short allowlist (git subcommands,
    ls/pwd/mkdir/swift/swiftc/xcodebuild, dotnet/npm/pnpm/yarn/npx subcommands, node/python3 with
    a script file never `-c`/`-e`, bash with a `Tools/` script, pytest/harness/ffmpeg/ffprobe,
    bare `cd`), none may contain `$(`/backtick/`<`/`>`/`<<` (checked on the RAW segment text, not
    rejoined tokens — `shlex`'s own punctuation tokens lose that adjacency), none may be an env
    assignment, and (except git/mkdir/ls) none may carry a short `-p -P -a -w -N -u -U` flag
    (glued or not). Otherwise only the first segment's own program name is shown, and only when
    it is itself a plain word, does not ALSO trip the present per-line rule, AND the command had
    more than that one bare token (a single-token "command" IS the secret, not a name + hidden
    args — this was the one real gap PM's "command" surface still had after the first pass: 7/67
    single-token fakes like a bare dropbox/slack/square/mapbox/ssh-key/jwt-shaped token leaked as
    their own "program name"). A shown command still passes the present per-line rule underneath
    (defense in depth, not a replacement).
  - **Item 2 (output allowlist)**: `output_is_allowed`/`build_output_display` — output is shown
    only after a SHOWN command whose own program is on a SECOND, smaller list (same minus
    `git diff`/`show`/`log`, and minus node/python3/cd entirely — nothing that can print a file's
    own contents). Otherwise the whole output collapses to one line, `OUTPUT_HIDDEN`. A result
    line whose JSON did not parse (the log writer cut it) never shows output either way.
  - **Item 3 (steps)**: `_step_label` per kind — terminal reuses rule 1; read/edit show the
    file's own base name only (never shown unless it looks like `name.ext` and passes the
    per-line rule); search shows a base name too but ONLY from the text after the first comma —
    the pattern itself is never shown, matched or not; web shows the URL's host only; everything
    else (agent/other) shows its verb, no argument ever.
  - **Item 4 (free text whole-wipe)**: `redact()` gained an optional `replacement` parameter and a
    new first check, `_free_text_should_wipe` — an opaque run, a known vendor prefix, or a
    password tool WITH ARGUMENTS (requires non-whitespace text after the match; a bare mention
    with nothing after it is an ordinary sentence and is untouched) replaces the WHOLE text with
    `replacement` (the caller's own role/state word: PM title -> "PM", a progress/status label ->
    "working", a task title -> its own role). An ordinary sentence with none of these three shapes
    still goes through the existing per-pattern masking exactly as before.
  - **Item 5**: `stats` gained `commands_total`/`commands_shown`, `output_blocks_total`/
    `output_blocks_shown` (one count per whole command/output block, not per line, matching the
    brief's own phrasing) alongside the existing per-line `steps_total`/`steps_hidden`.
  - Per the user's own correction: every "0 leaks" test added is paired with its OWN positive
    control proving the SAME function still shows real, harmless content through a REAL
    `-> terminal(...)`/`-> read_file(...)` log line (not a bare string) — otherwise hiding
    everything unconditionally would also pass "0 leaks" and prove nothing. 38 new tests; no
    patterns added for individual tool names (per the brief's own instruction) — the allowlist
    and the three structural item-4 triggers are the only new surface.
- Current state: `bash Tools/test-server.sh` 132/132 green (both with Hermes importable and
  blocked). `attack.py` unaffected: 0/84 leaking. `attack2.py` seeds 11-15: 0 leaks for command,
  output, cut output and step; every one of the six control commands "shown". Real `/opt/data`:
  6 groups ~0.14s; commands 9 shown/34 hidden of 43; output blocks 2 shown/41 hidden of 43; steps
  129 shown/388 hidden of 517; Hermes re-scan of the full feed JSON unchanged.
  NOT chased (explicitly outside the brief's own Done line, and would mean "patterns for single
  shapes" for item 4, which the brief forbids): `attack2.py`'s "output after build (info)" path
  (29/67, an ALLOWED-output command whose own text still trips the present per-line rule — a
  defense-in-depth gap, not an allowlist gap) and "free text" path (38/67, mostly new
  password-CLI tool NAMES the round-3 `_PASSWORD_TOOL_RE` does not recognize).
- Next steps: item 6 (README), then the full Done checklist (harness verify, CI, board).
- Blockers: none.

## 2026-12-25 22:05 — server lane round 4 item 6: README documents the allowlists
- What changed: added a "Round 4" README section: the allowlists themselves (and how to add a
  program to either one), the per-kind step rules, the free-text whole-wipe rule, and the counts.
  Corrected round 3's own "ONLY this mechanism" claim in place (a denylist has the same losing
  race a masking allowlist does — round 4's own 2nd attack proved it) rather than leaving it to
  silently contradict round 4. Stated plainly what is left, per the brief's own instruction: a
  build/test tool on the output allowlist whose own stdout holds a secret shape the present
  per-line rule does not recognize, and a free-text sentence naming a password tool outside
  `_PASSWORD_TOOL_RE`'s fixed list — both acknowledged gaps in the per-line safety net, not a
  false claim about the allowlist gate.
- Current state: `bash Tools/test-server.sh` 132/132 green, docs match the code.
- Next steps: `harness verify server`, CI on the final SHA, `done` on the board.
- Blockers: none.

## 2026-12-25 22:20 — server lane round 4, Mac CI found 8 new tests assumed Hermes everywhere
- What changed: Mac CI (run 51846942030) failed 8 of the new round-4 tests because the Mac
  runner has no `/opt/hermes` — the EXACT mistake made (and fixed) earlier in round 3, repeated
  for the brand-new tests this round added. Added `force_redactor` to all 8 (the positive
  controls for command/step/read/web, the cut-result-JSON test, 2 step-label tests, 1 new-fixture
  output test). Verified BOTH with Hermes importable and with it import-blocked (local Mac-CI
  simulation) before pushing this time, not just assumed.
- Current state: `bash Tools/test-server.sh` 132/132 green both ways.
- Next steps: re-dispatch Mac CI on the new SHA and wait for green, then `done` on the board.
- Blockers: none.

## 2026-12-25 21:05 — server lane round 3 items 3-7: fail-closed, working_since, titles, order
- What changed:
  - **Item 3**: `_reduced_free_text(state, percent)` — without the real Hermes redactor, a task's
    title/status line reduce to state words + percent (not the goal/progress text itself); a PM's
    status line does the same. Progress `label` is nulled (percent/completed/total stay).
  - **Item 4 (real bug fix)**: `pm_state_and_working_since` no longer uses `last_activity_at` for
    `working_since` when no delegation is running — that value moves on every step, so a row
    Johnny crossed off mentally kept coming back. It now uses the session's own LATEST `user`
    message timestamp (the start of the current turn), read by `pm_progress` from the same
    `messages` scan it already does, stable across every assistant/tool row until a genuinely new
    user message arrives. The running-delegation branch is untouched (already used the earliest
    dispatch, immune to a second delegation in the same turn).
  - **Item 5 (real bug)**: multiple active Slack threads in one project/channel each produced
    their own PM row, all titled identically "<project> PM". New `_dedupe_pm_titles_in_group`:
    the single newest PM (by `updated_at`) keeps a bare "PM" (the group header already names the
    project — round 2's "<project> PM" repeated it, which was itself the bug); every other PM
    row gets its own session title (already redacted), cut to 40 characters, or "PM · <n>" when
    it has none (or when Hermes is unavailable — no free text trusted there either). `pm_title()`
    is kept only as a harmless no-op shim for any external caller of the old name.
  - **Item 6 (real bug)**: `project_title_for_channel` now prettifies a registry `## ` header
    that is ITSELF just a lowercase slug ("## agent-huddle" -> "Agent Huddle"); a header that
    already has real casing is left verbatim. `channel_name_fallback`/`read_slack_channel_sessions`
    strip a chat name's own leading "#" (real data had one).
  - **Item 7**: groups now return in `_group_sort_key` order — any group with a `working` agent
    first, then newest activity, ties by id — so the list never visibly reshuffles between polls
    of the same real state.
  - 17 new tests (unit-level for `pm_state_and_working_since`/`pm_progress`/
    `_dedupe_pm_titles_in_group`/`_group_sort_key`/`channel_name_fallback`, plus a fail-closed
    free-text test and two registry-prettify tests); 3 existing tests updated for the new bare
    "PM" title and the prettified-slug title.
- Current state: `bash Tools/test-server.sh` 103/103 green. `attack.py` still 84 cases, leaking: 0,
  over-redacted: [] (unaffected, different surface). Both with Hermes importable and blocked.
- Next steps: real-box run (counts, timing, hidden/shown line counts), docs, `harness verify
  server`, CI, `done`.
- Blockers: none.

## 2026-12-25 21:15 — server lane round 3, README corrected to describe withholding
- What changed: `Server/huddle/README.md` gained a "Round 3" section explaining item 1's
  withhold-not-mask mechanism for tool-call content, and the real bugs items 4-7 fixed
  (`working_since` drift, duplicate PM titles, slug group titles, group order). The round-2
  "Fail closed" and "Titles" bullets, which no longer describe reality, are corrected in place to
  point at round 3 instead of silently contradicting it (the brief's own "Done" requirement: the
  README must describe withholding, not claim complete pattern coverage).
- Current state: `bash Tools/test-server.sh` 103/103 green, docs match the code.
- Next steps: the real `/opt/data` read-only run (counts, timing, hidden/shown line counts),
  `harness verify server`, CI, `done` on the board.
- Blockers: none.

## 2026-12-25 21:25 — server lane round 3, real-box run found a real bug: hash-slug channels
- What changed: the real-box run (`test_build_feed_real_opt_data`) showed a group literally
  titled "#brainstorming" — item 6's channel-name "#" strip only touched `chat_name` fallbacks,
  not the ROOT CAUSE: registry.md's own channel-index line for a "no project" channel is
  sometimes just `C0X \u2192 #brainstorming (executive, no project)` — the registry's OWN slug
  carries the "#", so both the group id and (since `_prettify_slug` can't un-capitalize a "#")
  its title kept it. Fixed at the source: `_parse_registry_channel_map` strips a leading "#" off
  the slug the moment it is parsed, so neither the id nor the prettified title ever carries one.
  Also added `stats` dict wiring to the real-data test, reporting the brief's own "how many
  terminal lines/steps are hidden" counts (never content).
- Current state (real `/opt/data`, this run): 6 groups (Agent Huddle, Anybodygottalight,
  Mixemergency Api, Brainstorming, Scratchvision Mobile, Legendsonly) in ~0.22s; terminal lines
  21 hidden of 92 total; steps 48 hidden of 493 total; Hermes re-scan of the full feed JSON:
  unchanged. `bash Tools/test-server.sh` 104/104 green. `attack.py` unaffected: 0/84 leaking,
  over-redacted: [].
- Next steps: `harness verify server`, CI on the final SHA, `done` on the board, report per item.
- Blockers: none.

## 2026-12-25 21:35 — server lane round 3, Mac CI found 2 tests assuming Hermes everywhere
- What changed: Mac CI (run 51844290230) failed two existing e2e tests
  (`test_build_feed_end_to_end`, `test_build_feed_older_finished_batch_drops_but_keeps_still_running`)
  because the Mac runner has no `/opt/hermes` — item 3's new fail-closed free-text reduction
  correctly kicked in there, so task titles came back as `"idle 40%"`/`"working"` instead of the
  real `"server"`/`"beta"`/`"gamma"` the tests expected. Both tests predate the `force_redactor`
  fixture (round 2) and never adopted it; added it to both, same as every other structural test
  that checks real title/label content rather than Hermes' own redaction.
- Current state: `bash Tools/test-server.sh` 104/104 green, verified BOTH with Hermes importable
  (this box) and with it import-blocked (local Mac-CI simulation) before pushing, not just
  assumed this time.
- Next steps: re-dispatch Mac CI on the new SHA and wait for green, then `done` on the board.
- Blockers: none.

## 2026-12-25 20:35 — server lane round 3 item 2: redact() class coverage — attack.py 0/84
- What changed: `redact()` now runs `_CLI_FLAG_SECRET_RE`/`_BARE_KV_SECRET` BEFORE Hermes (its own
  env-assignment pass stops at the first whitespace, so a QUOTED value containing a space —
  `password="P@ss w0rd!..."`, `--password "value with space"` — came back only partially masked
  if Hermes saw it first; checked directly). New dedicated patterns for every shape `attack.py`
  found: sshpass (both quoting styles), mysql/mysqldump/psql glued `-p` (with a negative
  lookbehind fix — the bare `-p` was matching the SECOND `-p` inside `--password` itself,
  replacing the flag and leaving the real value after the space untouched), lftp's comma-password,
  htpasswd's trailing arg, a CLI long-flag pattern (`--password VALUE`, space form), a SAS/Azure
  `sig=` query param, a Slack webhook URL, a "the password is X" sentence form, an XML sensitive
  element, and JSON `code`/`code_verifier`. `_BARE_KV_SECRET`'s/`_JSON_KV_SECRET`'s keyword sets
  now use bare `pass` (subsuming password/passwd/passphrase/anypass as a word or name part, per
  the brief's own phrasing) instead of listing each form. Every vendor prefix in `_SECRET_PATTERNS`
  dropped its minimum body length to 4+ (was 10-30+) so a CUT-OFF prefix (a log tail stopping
  mid-token) still gets fully redacted; added `shpat_`/`SG.`/`ya29.`/`dop_v1_`/`gitlab_`/`glpat-`/
  `sk-proj-`/`rk_live_`/`xapp-`/`npm_`/`hf_`, missing before. 16 new regression tests (own
  concatenation-built fakes, distinct from `attack.py`'s own seed/values) lock in every class.
- Current state: `attack.py` — **84 cases, leaking: 0; over-redacted: []** — with BOTH
  `/opt/hermes/.venv/bin/python3` and the project's own venv interpreter. `bash Tools/test-server.sh`
  91/91 green, both with Hermes importable and with it import-blocked (Mac-CI simulation).
- Next steps: items 3-7 (fail-closed free text, working_since drift, PM title dedup, slug
  prettify, group ordering), then the real-box counts, docs, gates, CI, `done`.
- Blockers: none.

## 2026-12-25 20:10 — server lane round 3 item 1: withhold, don't mask, for tool-call content
- What changed: PM's own `attack.py` run (18/84 leaking: sshpass, mysql -p, lftp, htpasswd, curl
  glued -u, cut vendor prefixes, SAS sig, Slack webhook, "password is X" sentences, XML, JSON
  `code`, quoted values with spaces) proved pattern-masking cannot be the primary defense for
  arbitrary tool output. New `hide_tool_text(text) -> (result, total_lines, hidden_lines)`:
  decides per RAW line, before any cut, whether it could hold a secret — `redact()`/Hermes
  changes it, a sensitive word anywhere (even inside a longer name: pass/pwd/secret/token/
  credential/api key/access key/private key/auth/cookie/bearer/signature/sig=/code_verifier/
  webhook), a password-taking CLI (sshpass/htpasswd/lftp/mysql+family/curl+wget -u/--user incl.
  glued/openssl/docker login/security/ftp), a known vendor prefix even cut off, or an opaque
  20+ char run mixing letters+digits (allowing 40-char hex/UUIDs/short path segments) — and
  replaces the WHOLE line with `HIDDEN_LINE`, never a partial mask. A private-key block hides
  every line from BEGIN through END or to end-of-text; a line that opens a sensitive key with no
  value yet also hides the next line. `build_terminal`/`build_steps` now use this (NOT `redact()`
  patterns) for command/output/step-argument content — pattern masking there is REPLACED, not
  supplemented, per the brief. Both gained an optional `stats` dict param (never part of the feed
  contract) that tallies `terminal_lines_total/hidden` and `steps_total/hidden`, threaded through
  `build_agent_from_task`/`build_feed`, for the brief's own "how many are hidden" ask.
  New tests send every attack.py SHAPE class (built fresh here, different seed/values) through
  `build_terminal` as command AND output, and through `build_steps` as a step argument, asserting
  no 6-char slice of the fake secret survives anywhere — proving item 1 directly (attack.py itself
  only exercises `redact()`, never this surface).
- Current state: `bash Tools/test-server.sh` 75/75 green, both with Hermes importable and with it
  blocked. `attack.py` still 18/84 leaking (expected: it calls `redact()` only — item 2, next).
- Next steps: item 2 (extend `redact()`'s own patterns with the leaked shapes) to get `attack.py`
  to 0, then items 3-7.
- Blockers: none.

## 2026-12-25 17:55 — server lane round 2, fixing gap 1/2 of the budget-stop list
- What changed: `feed_core.redact()` now runs this module's own vendor-prefixed/opaque token
  patterns (`ghp_`, `ghs_`/`gho_`/`ghu_`/`ghr_`, `github_pat_`, `AIza`, `sk-`, `sk_live_`, `AKIA`,
  JWT, `xox*`, `Bearer`/`Basic`, `Pwd=...;`, credential URLs) FIRST and ALWAYS, fully replacing the
  whole match — Hermes' own `redact_sensitive_text` masks these with a partial head/tail reveal
  ("ghp_ab...klmn") that leaks real secret-BODY characters beyond the public vendor prefix, which
  the brief's hard gate (now confirmed directly by Johnny) treats as a leak. Added
  `_BARE_KV_SECRET` (a bare `key=value`/`password=value` match anywhere in the text — Hermes' own
  lowercase env-assignment pass only fires at a line start or after an underscore-joined prefix,
  so "db password=x connect" slipped through; proven by running the real import directly, not
  assumed) and `_URL_CREDENTIALS`, both applied unconditionally on top of Hermes. Rewrote the
  `test_build_terminal_redacts_and_caps_output` assertion to check the real secret body is absent
  (not the literal substring `"ghp_"`, which a partial-reveal mask can legitimately still contain).
- Current state: `bash Tools/test-server.sh` 50/51 (one known failure: `test_build_feed_end_to_end`
  needs the `sessions` fixture schema extended for the new columns — next commit).
- Next steps: fixture schema, then tests for items 3-8, then docs, then the real-data run.
- Blockers: none.

## 2026-12-25 18:05 — server lane round 2, sessions fixture schema (gap 3)
- What changed: `_make_state_db`'s `sessions` fixture table extended with the columns round-2 code
  actually reads (`source`, `parent_session_id`, `model_config`, `end_reason`, `chat_id`,
  `chat_type`, `origin_json`); a keyword-friendly `_session(...)` helper replaces bare positional
  tuples at call sites. `test_build_feed_end_to_end` now also asserts the PM row's title
  (`pm_title(group title)`, never the raw session `display_name`) and `session_id` (set on the PM,
  null on every member row).
- Current state: `bash Tools/test-server.sh` 51/51 green again.
- Next steps: tests for items 3-8 (finished-agent step states, PM working/done/idle +
  working_since, PM-without-delegation groups, batch pruning), then docs, then the real-data run.
- Blockers: none.

## 2026-12-25 18:20 — server lane round 2, tests for items 3-8
- What changed: new tests covering every remaining brief item: `test_build_steps_last_step_state_matches_agent_state`
  (item 3, done/failed/idle finish the checklist correctly, only "working" still shows "running");
  `pm_state_and_working_since` tests (item 4: a running delegation or recent activity means
  working, a stale PROGRESS line alone does not, done/idle split on last percent==100);
  `compression_lineage_root`/`pm_session_id` tests (item 6: walks a real continuation chain,
  stops at a branch/delegate fork, degrades on a missing row/older schema, null for every
  non-Slack source); `pm_title` (item 7); `read_slack_channel_sessions` (item 5: filters
  `source == "slack"` + `chat_type == "group"` + the 24h window) plus a full
  `build_feed` end-to-end proving a PM-only group appears for a session that never delegated; and
  a `build_feed` end-to-end for item 8 proving an older FINISHED delegation batch's member drops
  while a still-RUNNING older-batch member and the newest batch both survive (the "still running"
  member uses its own freshly-timestamped log, not the shared fixture log, so the proof is really
  about the batch rule and not a staleness coincidence).
- Current state: `bash Tools/test-server.sh` 64/64 green.
- Next steps: README/MEMORY docs for round 2, then the real `/opt/data` read-only run (counts,
  timing, group titles, before/after Hermes redactor comparison), then the gates.
- Blockers: none.

## 2026-12-25 18:35 — server lane round 2, docs
- What changed: `Server/huddle/README.md` gained a "Round 2" section documenting the layered
  redaction order (own private-key/vendor-token full-strip → Hermes' real redactor → own bare
  key=value/URL-credential patterns, fail-closed when Hermes is unimportable) and the true-state/
  session-id/PM-without-subagents/title/batch-pruning rules. `docs/design/feed-contract.md`'s
  `session_id` field gained one clarifying line: it resolves to the compression-lineage root
  `session.resume` actually accepts, not necessarily the dispatching session's raw id. `MEMORY.md`
  gained one architecture-decision bullet on the redaction layering (the prior entry's "feed's
  redaction misses JSON-style secrets" is now resolved and explained).
- Current state: `bash Tools/test-server.sh` 64/64 green, docs match the code.
- Next steps: the real `/opt/data` read-only run (counts, timing, group titles, before/after
  Hermes redactor comparison over the full JSON — no log/feed content pasted anywhere), then
  `harness verify server`, then CI.
- Blockers: none.

## 2026-12-25 19:05 — server lane round 2, the real "Done" scan found a real gap, now closed
- What changed: the brief's own acceptance check ("run Hermes' redactor over the complete feed
  JSON; it must change nothing") FAILED the first time against this box's real, live data — a
  developer agent's `terminal.output` (real content, never logged or pasted anywhere) changed
  under a direct `redact_sensitive_text(force=True)` re-scan even though it had already been
  through `feed_core.redact()` (which itself already calls Hermes). Proven NOT a per-call
  non-determinism issue (two back-to-back `_HERMES_REDACT` calls on the same fixed string always
  agree, and a value it already changed once is stable under a second call) — it is specifically
  that going through `redact()` once, mid-pipeline, on real data can still miss something a later,
  independent call on the SAME resulting string catches. `redact()` now loops Hermes' pass to a
  fixed point (bounded at 4 iterations) instead of calling it once. `build_feed()` additionally
  runs a brand-new `_final_document_scrub`: a last pass over EVERY string leaf of the assembled
  feed dict, blanking (`"[redacted]"`) any leaf Hermes' redactor still wants to change on a direct
  re-scan, rather than ever returning it — this is what actually makes the brief's "Done" bar true
  for real, independent of the underlying cause. Verified 4/4 consecutive real runs: "unchanged".
  Two new fixture tests cover `_final_document_scrub` directly (blanks a flagged leaf, leaves
  clean siblings and non-string leaves untouched; no-ops when Hermes is unavailable).
- Current state: `bash Tools/test-server.sh` 66/66 green. Real `/opt/data` run: 6 groups
  (scratchvision-mobile, legendsonly, agent-huddle, mixemergency-api, anybodygottalight,
  #brainstorming) in ~0.14s; Hermes re-scan of the full JSON: unchanged (4/4 runs). No log/feed
  content pasted here or anywhere else.
- Next steps: `harness verify server`, then dispatch Mac CI on this branch and wait for green.
- Blockers: none.

## 2026-12-25 19:10 — server lane, reverting an out-of-footprint edit
- What changed: `harness verify server` flagged `docs/design/feed-contract.md` as OUT OF
  FOOTPRINT (this lane owns only `Server/huddle/` + `Tools/test-server.sh` + `handoff.md` +
  `MEMORY.md`) — a prior commit's clarifying line on `session_id` touched that file by mistake.
  Reverted it to the pre-round-2 version with `git checkout 7774197 -- docs/design/feed-contract.md`;
  the same clarification is already in `Server/huddle/README.md`'s round-2 section, which this
  lane does own.
- Current state: `bash Tools/test-server.sh` 66/66 green, unchanged by this revert (docs-only).
- Next steps: `harness verify server` again, then CI.
- Blockers: none.

## 2026-12-25 19:25 — server lane round 2, CI found a real portability gap, now closed
- What changed: Mac CI (run 51825925485) failed `Server plugin tests` — the Mac runner has no
  `/opt/hermes` at all (this plugin's real deployment target is the VPS, which always does), so
  `redactor_available()` correctly reported False there (fail-closed working as designed), but
  five tests had assumed Hermes is always importable and broke: (1) `test_redact_json_secret_...`
  genuinely needed a fix, not just the test — this module's own patterns had no JSON-quoted-key
  coverage at all (`"password": "..."`/escaped-JSON-in-JSON), relying entirely on Hermes for one
  of the brief's own explicit hard-gate cases; added `_JSON_KV_SECRET`, applied ALWAYS and FIRST,
  independent of Hermes. (2) Four structural tests (`build_steps`/`build_terminal` label/shape
  assertions) don't test Hermes' own redaction content, so they now use a new `force_redactor`
  fixture (a pass-through stand-in for `_HERMES_REDACT`) to stay host-independent; this module's
  own always-on patterns still run underneath it. (3)
  `test_redactor_available_reflects_real_import` is now conditional on `/opt/hermes` actually
  existing on the current host, asserting True on the VPS and False elsewhere, instead of assuming
  one host everywhere.
- Current state: `bash Tools/test-server.sh` 66/66 green BOTH with Hermes importable (normal, this
  box) and with it deliberately blocked (simulating the Mac runner) — verified both paths directly,
  not assumed. `bash Tools/test.sh` (Swift core, under `flock`) 183/183. `harness verify server`:
  only the expected `build` NOT RUN (platform darwin required, this host is linux).
- Next steps: re-dispatch Mac CI on the new SHA and wait for green.
- Blockers: none.

## 2026-12-25 17:41 — PM (Johnny5), saving lane server after the budget stop
- What changed: work in progress committed as found, UNVERIFIED: feed_core.py redaction, states, session ids and batch pruning written; 2 redaction tests FAIL, fixture lacks new sessions columns, items 3-8 untested.
- Current state: not mergeable.
- Next steps: the lane finishes its brief and runs the gates.
- Blockers: none, the budget is raised.

## 2026-12-25 15:35 — PM (Johnny5), after merging the nine lanes
- What changed: run 20261225-144714-21a1 merged and pushed (`e8ca56f`). Its harness test gate stayed red only because `build` cannot run on Linux; the Mac build of the same commit is green (run 51805901085). Now pinned for the next run: `HuddleAgent.session_id`, stubs `PromptRules`/`PromptWatcher`, `SessionController.refreshedAccessToken()`, `FeedClient(refreshedTokenProvider:)`.
- Current state: the demo team works. Live mode does not yet: answers use the unwired `AnswerSocket()`, the demo switch in Settings writes a key nobody reads, prompts never reach the app, and the feed's redaction misses JSON-style secrets. The feed plugin is NOT installed on the VPS and must not be until that is fixed.
- Next steps: second harness run, lanes `server`, `prompts`, `auth`, `wire`, `look`.
- Blockers: none.

## 2026-12-25 15:05 — server lane, real feed reader
- What changed: `Server/huddle/dashboard/feed_core.py` (NEW, pure/injectable-root functions) +
  `plugin_api.py` now calls it instead of the stub. Reads, read-only: `state.db`'s
  `async_delegations`/`sessions`/`messages` (same file `founder-os` already reads), delegation
  `manifest.json` + `task-N.log` tails under `cache/delegation/live/`, and `registry.md`'s
  channel index (the arrow-line block, which — unlike my first assumption — sits under its own
  `## ` header like every project section; fixed before the first real-data run). Builds groups
  (by registry project, else the channel name from `sessions.json`, else "Other"), one PM row
  per group (from the dispatching session's own `PROGRESS:` line) and one row per delegation
  task (role from goal text, title from a `` `lane `id`` `` backtick or a path-stripped headline,
  state from manifest status + a 30-min staleness check, last-12 tool-call steps and a redacted
  terminal snapshot tailed from the log, never the whole file). `requests` is always `[]` —
  `Server/huddle/README.md` documents, with file:line citations, why no supported cross-process
  read of the gateway's open prompts exists (dashboard and gateway are separate OS processes;
  the one durable copy, `state_meta`'s prompt ledger, is explicitly documented as not a plugin
  query surface, so it is not read either). Redaction (`feed_core.redact`) runs before any
  truncation, covering tokens/AWS keys/JWT/Bearer/key=/password=/credential URLs/private-key
  blocks/env vars named *KEY*|*TOKEN*|*SECRET*|*PASSWORD*.
- Current state: `bash Tools/test-server.sh` 42/42 (was 3/3): fixture tests for every pure
  function plus one real, read-only call of `feed_core.build_feed()` against this box's actual
  `/opt/data` (found 4 real groups in ~50ms) and a 200-synthetic-delegation timing test (well
  under the 200ms budget). `test_plugin_api.py` now monkeypatches `feed_core.build_feed` for its
  two deterministic-shape tests and keeps one smoke test hitting the real route directly.
- Next steps: none planned by this lane; the PM wires the route's auth/mount after merge.
- Blockers: none.
## 2026-12-25 — lane `detail` — header/checklist/terminal to the brief
- What changed (files owned by `detail` only): `Core/Presentation/DetailText.swift` gained
  `visibleSteps(_:limit:)` — a pure, tested window function that keeps the running step (and its
  surroundings) on screen instead of silently truncating a long checklist, falling back to the
  last `limit` steps when nothing is running; `hiddenEarlierLabel(_:)` for the "N earlier" row;
  `commandLine(_:)`/`outputLines(_:limit:)` replacing the old single-string `terminalLines` so the
  Terminal panel can show up to 5 lines of real output, always the LAST lines (split on `\n`).
  `UI/Detail/Checklist.swift`: now takes `compact`, applies the window (limit 8, or 4 in compact —
  matches the MIT source's shortening) and renders the "N earlier" row above the list when steps
  are hidden. `UI/Detail/TerminalPanel.swift`: added the `Terminal` label with its icon as its own
  header row (was an overlay on top of the text, which could run text under the icon on long
  output — now icon and text never share a line) and switched to `commandLine`/`outputLines`.
  `UI/Detail/TerminalPanel.swift`'s `DetailScreen`: checklist is now unconditional (it already
  renders "No steps yet" itself) — compact mode only shortens it per the brief, it no longer
  vanishes entirely; the terminal panel still fully hides in compact, per the brief. `Agent
  HuddleTests/DetailTextTests.swift`: rewritten/extended for all of the above (window at/under/
  over limit, running step near start/middle/end, no running step, output truncation, label
  format) — net +11 tests.
- Current state: `bash Tools/test.sh` 79/79 (was 68 base-contract-pin), `bash Tools/test-server.sh`
  3/3, `swiftc -parse` clean on all three touched UI files. Nothing else in the footprint touched;
  `git status` shows only the 4 owned files. Dispatching Mac CI next.
- Next steps: CI dispatch + wait, download snapshots, compare `detail`/`permission-detail`/
  `team-request` screens to `docs/reference/sheet.jpg`, post `done` on the board.
- Blockers: none. No cross-lane contract needed — detail only consumes frozen `Core/Contract`
  types and `HuddleStore`/`Components`/`RequestCard` already pinned by other lanes' contracts.
## 2026-12-25 — lane `list` — CI round 1 review: fix the failed-row red bar
- What changed: `UI/List/GroupRow.swift` (`RowProgressBar`). CI run 51803281843 was green (80
  tests = base 70 + 10) and the `list`/`permission`/`team` snapshots otherwise matched
  `sheet.jpg` (icons always visible with no title overlap, the lime asking row + `<member
  title>` line, "failed" in red / "idle" in gray on the status line, no duplicate state word).
  But `.colorMultiply(Color.red.opacity(0.85))` on the frozen `ProgressBar`'s own low-alpha grey
  fill rendered indistinguishable from `.idle`'s plain grey bar in the snapshot — too faint a
  tint to read. Replaced with a visible `Capsule().fill(Color.red.opacity(0.45))` overlay on top
  of the grey bar instead, so `.failed` reads as muted red at a glance, not just via its status
  text.
- Current state: `bash Tools/test.sh` 78/78 unaffected (this is a View-only fix; `RowText`
  untouched). `swiftc -parse` clean on the edited file.
- Next steps: push, dispatch CI round 2, confirm the failed-row bar is now visibly red in the
  snapshot, then post `done` on the swarm board.
- Blockers: none.

## 2026-12-25 — lane `list` — group rows, team screen, done-earlier row (brief: briefs/list-full.md)
- What changed: `Core/Presentation/RowText.swift` gained the status-line precedence the brief
  calls for (asking member's own state in lime > a just-sent answer outcome in lime for 2s >
  the PM's own step, muted red when the PM itself `.failed`) as `groupStatus`/`memberStatus`,
  plus `barRepeatsStateWord`/`groupBarRepeatsStateWord`/`memberBarRepeatsStateWord` (never show
  the state word twice, left on the subtitle and right on the bar), `groupTapOpensAgentDirectly`
  (single-member group opens its agent, others open the team screen) and `anyBusy` (header dot
  lights lime on any `.working` agent — the MIT `anyBusy`, not `AttentionRules.needsAttention`
  which is shell lane's "something needs Johnny"). All ten new cases are tests in
  `RowTextTests.swift` (13 tests total in that file now). `UI/List/GroupRow.swift`: fixed the bug
  the brief names ("today an asking row keeps the PM's step") via `RowText.groupStatus`; added
  the `<member title>` line above the card when the asking agent isn't the PM; the arrow/X icons
  are always visible (not hover-only) via a new `CrossOffButton` (red "Close" pill on X hover,
  frame 12) replacing the old `opacity(hovering ? 1 : 0)` pair; lime outline keeps its soft glow
  (`.shadow`) on the asking row; tapping opens the single member directly for 1-agent groups;
  title reserves 44pt trailing so it never runs under the now-always-visible icons; the PM's
  progress bar routes through a new local `RowProgressBar` (muted red for `.failed`, no
  duplicate state word for `.failed`/`.idle`/`.done`/`.needsPermission`/`.asksQuestion` — the
  shared `ProgressRow`/`ProgressBar`/`IndeterminateBar` in the frozen `Components.swift` are
  reused, tinted/stripped of their built-in word from the outside, never edited). Tracks the
  last focused request in local `@State` so the 2s answer-outcome label survives the request's
  removal from the feed (`HuddleStore.removeRequestFromFeed`). `UI/List/TeamScreen.swift`
  (`AgentRow`): the same status/outcome/bar/icon/glow treatment, member-row scoped. `UI/List/
  ListHeader.swift`: header dot now `RowText.anyBusy(store.feed)` instead of
  `store.needsAttention`, per the brief and MIT `anyBusy`.
- Current state: `bash Tools/test.sh` 78/78 (was 68, +10 new `RowText` tests), `bash
  Tools/test-server.sh` 3/3 unaffected. `swiftc -parse` clean on every edited `UI/List/*.swift`
  file (syntax only — no SwiftUI type-checker on Linux). Not yet proven: Mac build/CI, and the
  frame-12 hover pill / always-visible-icon layout against `docs/reference/sheet.jpg` snapshots
  (UI lanes are asked to look at the `snapshots` CI artifact — pending this lane's first CI run).
- Next steps: push, dispatch CI on this branch, read the build/test result and the snapshot
  artifact next to `sheet.jpg`, fix anything found (within this lane's footprint only), then
  post `done` on the swarm board with branch/sha/test count.
- Blockers: none. Footprint respected: only `Core/Presentation/RowText.swift`, `UI/List/*.swift`,
  `Agent HuddleTests/RowTextTests.swift` touched.
## 2026-12-25 — requests lane — permission card, question card, queue bar
- What changed: `Core/Rules/RequestRules.swift` — fixed `canSend`/`buildAnswer` single-select to
  drop a pick that is no longer in the prompt's own `choices` (multi-select already filtered this
  way; single select used to trust `picks.first` blindly). Added `showsAllowButton`/
  `showsDenyButton` (board contract 14:48:16: Allow needs `kind == .permission && !hasJobs &&
  choices.contains("once")`, Deny needs `choices.contains("deny")`, independent of `hasJobs`),
  `jobsHintText` ("Pick the jobs in Slack"), `permissionKeyHints`/`questionKeyHints` (omit a key
  hint when its button/option isn't actually there), `commandIsLong` (3-line/110-char heuristic
  ported from the MIT `CommandBlock`, now testable). `UI/Requests/PermissionCard.swift`: added the
  `CommandBlock` sub-view (monospace, 3 lines collapsed, `Show all`/`Show less` scrolling inside
  180pt, `Copy` via `NSPasteboard`, description from `request.detail` above when present); Allow/
  Deny/hint/key-hints now read `RequestRules` instead of ad hoc `!hasJobs` checks; buttons disable
  while `answerOutcome == .sending`. `UI/Requests/QuestionCard.swift`: lime `HOOK`-style header
  tag from `request.detail` (uppercased); typing non-empty free text on a single-choice question
  clears its pick, picking a single-choice option clears the free text (orchestrated here over
  `HuddleStore`'s existing `picks`/`otherAnswers`/`toggleChoice`/`setOtherAnswer` API — that state
  lives in `HuddleStore`, not this lane's files, so there's no new pure Core function for it);
  `Send` stays at 0.55 opacity (not near-invisible) and disables while sending; key hints via
  `RequestRules.questionKeyHints`. `UI/Requests/RequestCard.swift`: `AnswerOutcomeLine` — `.sending`
  now shows a small `ProgressView` spinner next to "Sending…"; `.alreadyAnswered` recolored dim ->
  lime to match `.sent` (brief: both are "one lime line"). `QueueBar.swift` unchanged — already
  matched the brief (`index of count`, arrows via `store.moveInQueue`, only shown when
  `count > 1`). `Core/Rules/RequestRules.swift`'s `togglePick`/`choiceIndex`/`buildAnswer`'s
  multi-select path were already correct, untouched.
- Current state: `bash Tools/test.sh` 78/78 (was 68 + this lane's 10 new tests: stale-pick
  canSend/buildAnswer x2, whitespace-with-choices, the five new pure functions, `commandIsLong`).
  `bash Tools/test-server.sh` 3/3 (untouched by this lane, re-run to confirm nothing regressed).
  `swiftc -parse` clean on all four touched UI files. CI dispatch next.
- Next steps: dispatch Mac CI on this branch head, confirm `Executed N tests` = 78 and green,
  download snapshots and eyeball `permission`/`question`/`queue`/`long` next to
  `docs/reference/sheet.jpg`.
- Blockers: none. Footprint respected: only `Core/Rules/RequestRules.swift`,
  `UI/Requests/*.swift`, `Agent HuddleTests/RequestRulesTests.swift`, this file.
## 2026-12-25 — shell lane — HotKey, Notifier, Sound, KeyMonitor, AttentionRules
- What changed: `Core/Rules/AttentionRules.swift` (pure, tested): kept `needsAttention`/
  `shouldPlaySound`/`shouldNotify` (unused call sites still only `HuddleStore.needsAttention`,
  exact signature preserved); added `soundToPlay(newRequestCount:finishedAgentCount:soundOn:)` ->
  `AttentionSound?` (one decision per poll regardless of how many events, `.needsYou` wins over
  `.finished` when both happen in the same poll, nil when sound is off) — the mechanism for "one
  sound when several arrive in one poll"; `notificationBody(for:)` (80-char
  `maxNotificationBodyCharacters` truncation of a permission/unknown command, full text for a
  question); `idsToWithdraw(delivered:stillOpenRequestIds:)` (empty in -> empty out, the
  mechanism behind `removeAnswered`'s required no-op). `Agent HuddleTests/AttentionRulesTests.swift`:
  20 new tests covering all of the above (rising-edge sound, off-means-silent, menu-bar-hidden
  notify, one-sound-per-poll with priority, 80-char truncation incl. unknown kind, full question
  text, empty-in/empty-out withdraw). `App/Shell/HotKey.swift`: real Carbon
  `InstallEventHandler`/`RegisterEventHotKey`; new `isRegistered` (false, no crash, if another app
  owns ⌃⌥A or any Carbon call fails — `handlerRef` is torn down again so a failed registration
  leaves zero side effects). `App/Shell/KeyMonitor.swift`: `start` now idempotent (guards
  `monitor == nil`, a second call while running is a no-op — was always installing a second
  monitor before). `App/Shell/Sound.swift`: real `NSSound(named:)` playback, `playAttention()`
  ("Funk") unchanged signature, new `playFinished()` ("Glass") per the board's cross-lane
  contract; both silent via `isSilenced` (CI headless, snapshot dir, or an XCTest process — same
  three-way check `Notifier` uses). `App/Shell/Notifier.swift`: real
  `UNUserNotificationCenter` behind a new `NotificationCentering` protocol so
  `UNUserNotificationCenter.current()` (traps unbundled) is only ever reached lazily through an
  injectable `centerProvider` closure — the real app's convenience init gates it on the same
  `isHeadless` check, a test constructs `Notifier` with the designated init and its own fake and
  bypasses that gate entirely. `notify`/`notifyFinished` ask permission once (`askedPermission`
  flag, never at launch), post title + `AttentionRules.notificationBody`, never a Allow/Deny
  action (no category registered — v1 has none). Clicking any notification calls `openAgent` with
  the posted `agentId` (its only non-default action). `removeAnswered` checks `!deliveredIds.isEmpty`
  before doing anything else, so it is a true no-op (never reaches the center) when nothing was
  ever posted. `App/Shell/PanelFocus.swift` unchanged — already a real, correct implementation
  (`makeFirstResponder(nil)` keeps a text field from grabbing the cursor on open).
- Current state: `bash Tools/test.sh` 88/88 (was 68, +20 `AttentionRulesTests`), `bash
  Tools/test-server.sh` 3/3, both on this Linux box. `swiftc -parse` clean on every file in
  `App/Shell/` (syntax only — AppKit/Carbon/UserNotifications symbols don't resolve on Linux,
  real typechecking happens on Mac CI). No file outside this lane's footprint touched;
  `AgentHuddleApp.swift`/`HuddleStore.swift` (core/PM-owned, frozen) left exactly as they were —
  they still call `Sound.playAttention()` from `handleFinished` rather than the new
  `playFinished()`, and nothing yet calls `AttentionRules.soundToPlay`/`notificationBody`/
  `idsToWithdraw`; per the board's pinned contract ("core must NOT call either yet... the PM
  wires both after the merge") that wiring is the PM's job post-merge, not this lane's.
- Next steps: push, dispatch Mac CI, confirm Build+Test green with `Executed 88 tests`, report.
- Blockers: none.

## 2026-12-25 — shell lane — CI GREEN (run 51802974715, head e310584)
- CI result: all steps succeeded — Project-file-is-generated check, Build, Test (`Executed 90
  tests, with 0 failures` = base 70 (68 Linux-side `swift test` + 2 Mac-only
  `SnapshotRunnerTests`) + this lane's 20 new `AttentionRulesTests`), Server plugin tests (3
  passed), App opens, Snapshots, snapshot artifact uploaded, build log uploaded. No Linux
  regression (`bash Tools/test.sh` 88/88, `bash Tools/test-server.sh` 3/3 on this box before
  dispatch). Posted `done` to the run board.
- Current state: shell lane's gates (test/server/build) all green on this exact SHA. Nothing
  left to do for this lane.
- Next steps: none for shell; the PM wires `Sound.playFinished()`/`AttentionRules.soundToPlay`/
  `notificationBody`/`idsToWithdraw` into the frozen `AgentHuddleApp.swift` after merge (per the
  board's pinned contract), and merges this branch.
## 2026-12-25 15:02 — lane `answer` — real AnswerSocket over `/api/ws`
- What changed: settled the handshake (`docs/design/answer-path.md`, brief item 1): a native
  client authenticates with its OWN bearer token as `?token=` on the WS upgrade (no ws-ticket
  round trip — that endpoint exists for browsers, which can't set `Authorization` on an upgrade);
  `session.resume` is the attach `approval.respond`/`clarify.respond` require
  (`SUBSCRIPTION_REQUIRED`, `gateway/session_authority.py:1549-1557`); any identity with a
  `user_id` gets `session:approve`/`session:respond` by default, so a second client (Agent Huddle
  alongside Hermes Desktop) is not blocked on capability; nothing in the gateway special-cases a
  Slack-started session's attach/answer, though this is read-only reasoning, not exercised against
  a live gateway. `Core/Answer/AnswerFrames.swift`: added `sessionResume`, `isGatewayReady`,
  `matchedReply(rpcId:in:)`, `receipt(from:)` — pure handshake frame + reply parsing, by JSON-RPC
  `id`, skipping unrelated events. `App/Answer/AnswerSocket.swift`: real `AnswerSocket` behind an
  injected `AnswerTransport`/`AnswerConnection` seam (`URLSessionWebSocketTask` in production) —
  connects on demand, `session.resume`, sends ONE answer, waits 10s for its reply, closes; retries
  once for any failure before the answer frame was sent, never after (`AnswerSocketError
  .afterSend`: "The answer may not have arrived. Check Slack."); a definite refusal reply (stale
  generation, choice not offered, no permission, storage unavailable) maps to its own plain
  sentence. Kept the no-arg `init()` compiling (swarm contract: lane `core` wires
  `init(baseURL:tokenProvider:)` into `AgentHuddleApp.swift` after merge). Tests: 5 new
  `AnswerFrames` cases (both platforms) + 8 new `AnswerSocketTests` (Mac-only, scripted fake
  transport: resolved, already resolved, refused, timeout, dropped before/after sending, events
  first, two concurrent answers).
- Current state: `bash Tools/test.sh` 73/73 (was 68 — the 5 universal `AnswerFrames` cases; the 8
  `AnswerSocketTests` are Mac-only and do not run on Linux). `bash Tools/test-server.sh` 3/3
  unaffected. `harness verify answer`'s `build` gate prints NOT RUN here (expected, darwin-only) —
  dispatching Mac CI next.
- Found, outside this lane's footprint: `HuddleStore.respond`'s catch uses `String(describing:
  error)` instead of `error.localizedDescription` (`App/HuddleStore.swift:287`), so none of this
  commit's careful plain-sentence `AnswerSocketError` messages actually reach Johnny through that
  call site yet — flagged in `answer-path.md` and on the swarm board; one-line fix for whoever owns
  that file.
- Next steps: dispatch CI on this branch, confirm green + `Executed N tests` = 70 (Mac baseline per
  the board) + 13 (5 Core + 8 socket), report.
- Blockers: none.

## 2026-12-25 15:05 — lane `answer` — CI GREEN (run 51803849753, head ee740d8)
- CI result: `xcodebuild build + test (macOS)` job SUCCEEDED on the shared runner. Build, Test,
  Server plugin tests, App opens, Snapshots, Upload steps all succeeded. `Executed 83 tests, with
  0 failures` (base 70 + 13: 5 `AnswerFrames` handshake cases + 8 `AnswerSocketTests`, matching the
  board's `base70+N` convention). Server plugin tests `3 passed, 0 failed` (unaffected).
- Current state: done per the shared rules (CI green on final SHA, test count = base + added).
  Posted `done` to the swarm board.
- Next steps: none for this lane; the PM merges and wires `AnswerSocket.init(baseURL:
  tokenProvider:)` into `AgentHuddleApp.swift`, and fixes `HuddleStore.respond`'s
  `String(describing: error)` (flagged above) so this lane's plain-sentence errors actually reach
  Johnny.
- Blockers: none.
## 2026-12-25 15:15 — auth lane — comment-only: note core's resolved demoMode/connectionChanged contract
- What changed: core posted (round-2 board, 15:09) `HuddleStore.demoMode` (get/set, passthrough to
  `AppSettings.showDemoOverride`, calls `connectionChanged()` on set) and that `connectionChanged`
  is now wired in `AppDelegate` — exactly the two gaps this lane flagged as `need`/`gotcha`. Both
  only exist in core's own worktree until the harness merges (same as shell's `Sound.playFinished`/
  answer's `AnswerSocket.init`, which core itself isn't calling yet either) — referencing
  `store.demoMode` now would fail THIS branch's build against the current `HuddleStore.swift`.
  Left `UI/Settings/SettingsScreen.swift`'s `liveSettings`/`connectionChanged()` workaround in
  place (CI-proven, run 51804495630) and updated its doc comment to point the PM at the exact
  swap to make post-merge: drop `liveSettings`, bind `demoTeamBinding` straight to `store.demoMode`.
  No functional change — `git diff` is comment-only.
- Current state: `bash Tools/test.sh` 81/81 unchanged. Last CI (run 51804495630, head 5335276)
  is green: Build/Test/Server/App-opens/Snapshots all succeeded, `Executed 95 tests, with 0
  failures` (81 Linux-visible + 12 Mac-only `AuthTests` + 2 Mac-only `SnapshotRunnerTests`).
  Snapshots (`settings`/`settings-connected`) reviewed with vision against the design: clean
  layout, correct labels/colors (Sign in = lime, Sign out = neutral, demo toggle present), no
  clipping/overlap. `settings-connected`'s empty URL field is `SnapshotRunner`'s own fixture never
  setting `store.dashboardURL` for that variant (core-owned file), not a Settings screen bug.
- Pushing this comment-only commit WITHOUT a third CI round (no code changed, prior SHA already
  proved green; `AGENTS.md` asks lanes to budget ~3 CI rounds).
- Next steps: none — lane complete pending the harness merge, at which point the PM applies the
  one-line `demoMode` swap this comment documents.
- Blockers: none.

## 2026-12-25 15:12 — auth lane — CI round 1 fix: missing `timeout` default through the protocol
- What changed: CI run 51804339035 (head 61021b7) failed Build: `SessionController.swift:149:72:
  error: missing argument for parameter 'timeout' in call`. `LoopbackListener.waitForCallback`'s
  default `timeout: TimeInterval = 300` only applies when called on the concrete type — Swift
  doesn't carry default argument values through a protocol requirement's dynamic dispatch, and
  `SessionController` calls it on the protocol-typed `listener: LoopbackListening?`. Fixed: pass
  `timeout: 300` explicitly at that one call site.
- Current state: `bash Tools/test.sh` 81/81 unchanged, `swiftc -parse` clean on every `App/Auth`/
  `UI/Settings` file. Pushing this as CI round 2.
- Next steps: dispatch, wait, confirm green + matching test count, download `settings`/
  `settings-connected` snapshots, report.
- Blockers: none.

## 2026-12-25 15:05 — auth lane — PKCE, LoopbackListener, SessionController, Keychain, Settings
- What changed: `Core/Auth/PKCE.swift`: real `S256` challenge (CryptoKit on Mac, a pure-Swift
  SHA-256 fallback for Linux, both proven against the RFC 7636 Appendix B vector + two more known
  SHA-256 vectors in `AuthTests`), `makeVerifier` explicit `SystemRandomNumberGenerator`, new
  `validatedBaseURL(_:)` (https-only except loopback for tests, strips a trailing slash/path/
  query/fragment Johnny pasted) used by both `SessionController` and Settings' validation message.
  `App/Auth/LoopbackListener.swift`: real `Network.framework` implementation behind a new
  `LoopbackListening` protocol (binds 127.0.0.1 only, one callback, verifies `state`, answers
  "You can close this tab.", 5-minute timeout, `stop()`/a second `bind()` closes any previous
  listener and fails its pending wait with `.cancelled`). `App/Auth/SessionController.swift`:
  full `signIn`/`signOut`/`validAccessToken` (init/method signatures unchanged per the queen's
  round-2 "frozen" decision — new `transport`/`opener`/`makeListener` params are all defaulted),
  a `SessionTransport` protocol + `URLSessionAuthTransport` matching
  `hermes_cli/dashboard_auth/routes.py`'s `auth_native_token`/`refresh`/`logout` shapes verbatim
  (read-only grep, never called against the live dashboard outside Johnny's own real sign-in),
  parallel-caller-shared refresh via one coalesced `Task`, 401→clear+`.notSignedIn` vs
  503/network→keep-session-and-throw, Cancel via `withTaskCancellationHandler` (no new HuddleStore
  API needed for that). `App/Auth/KeychainTokenStore.swift`: real `SecItemAdd`/
  `SecItemCopyMatching`/`SecItemUpdate`/`SecItemDelete`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
  (this device only), `service` injectable so tests never touch Johnny's real item.
  `UI/Settings/SettingsScreen.swift`: local URL draft (`NoteField`, saves on Return or "Sign in",
  never per keystroke), one red sentence on an invalid URL, `Sign in`/`Cancel`/`Sign out` button
  (`Sign out` never the lime primary), `Show demo team` switch. `AuthTests.swift`: 16 tests run on
  Linux (`Core/Auth` only — `App/Auth`/`UI/Settings` use AppKit/Network/Security/SwiftUI, which
  only compile for real in Xcode; guarded `#if canImport(HuddleCore)` same pattern as
  `SnapshotRunnerTests`), +12 Mac-only tests (`SessionControllerTests`/`KeychainTokenStoreTests`,
  fakes for `SessionTransport`/`LoopbackListening`, never touch the real Keychain/network).
- Current state: `bash Tools/test.sh` 81/81 (was 68 at branch cut, +13 net in `AuthTests` since
  the old 3-test stub suite is replaced), `bash Tools/test-server.sh` 3/3 (untouched),
  `swiftc -parse` clean on every `App/Auth`/`UI/Settings` file (syntax-only — Linux has no
  AppKit/Network/Security to type-check against; the Mac-only tests + CI's `xcodebuild build test`
  are what actually compile/run that code). Not pushed/dispatched to CI yet.
- Two gaps outside this lane's footprint, posted to the swarm board (`need`/`gotcha`, both for
  core, not blocking): (1) `HuddleStore` exposes no `demoMode` get/set (only `dashboardURL`), so
  the brief's "Show demo team" switch uses a second `AppSettings()` instance on the same
  `.standard` suite as a workaround (safe — `AppSettings` holds no state besides that suite, so
  the two stay in sync); a `HuddleStore.demoMode` property mirroring `dashboardURL` would let
  Settings drop that workaround. (2) `AppDelegate` never sets `store.connectionChanged` — Settings
  calls it after saving the URL or toggling demo team per the brief, but nothing rebuilds the
  feed/session services from `AppSettings` yet, so neither visibly takes effect until the app
  restarts. Did not touch `AgentHuddleApp.swift`/`HuddleStore.swift` (core-owned, frozen).
- Next steps: push, dispatch Mac CI, confirm build+test green and the Mac-only
  `SessionControllerTests`/`KeychainTokenStoreTests` pass for real, download `settings`/
  `settings-connected` snapshots and check against `docs/reference/sheet.jpg`, report SHA/run id/
  test count.
- Blockers: none (the two gaps above are workarounds + flagged, not blockers).
## 2026-12-25 — feed lane — client, transport, staleness, grouping rules
- What changed: `Core/Feed/FeedClient.swift` rewritten — `HTTPTransport.get` now returns a
  `TransportResponse` (statusCode/data/contentType) instead of bare `Data`, so `FeedClient` can
  map status codes without ever trying to JSON-decode an HTTP error body. `FeedClient.fetch()`:
  401 asks the token provider once more and retries exactly once, then throws `.signedOut`; 404 ->
  `.notInstalled` ("The team feed is not installed on the server", verbatim); 5xx -> `.serverError`;
  a transport throw (network error) -> `.networkError`; an HTML body (by `Content-Type` or by
  sniffing the first bytes when mislabeled — `FeedResponseRules.looksLikeHTML`, a redirect to a
  login page lands here too) -> `.signedOut`, checked BEFORE decoding so it's never mistaken for a
  decode failure; any decode failure, or a successfully-decoded `version > 1`, -> `.needsUpdate`
  ("This app needs an update to read the team feed", verbatim) — both read the same to the user:
  the app doesn't understand what the server sent. All five are `FeedClientError: LocalizedError`
  with plain-sentence `errorDescription`s, no raw case names. `RedirectPolicy.mayFollow(from:to:)`
  (pure, Core/Feed): the Bearer token may only follow a same-host redirect; added because the
  Bearer token must never leak to a different host on a redirect.
  `App/Feed/URLSessionTransport.swift` (Mac-only, not part of the Linux `HuddleCore` package —
  checked with `swiftc -parse`, clean): ephemeral `URLSessionConfiguration` (no cookies, no
  cache), 15s timeout, 5 MB body cap (`URLSessionTransportError.bodyTooLarge`), and a
  `URLSessionTaskDelegate` redirect callback that calls `RedirectPolicy.mayFollow` — cross-host
  redirects are never followed (`completionHandler(nil)`); same-host redirects are followed with
  the same token explicitly re-attached (not relying on OS-version-dependent default header
  forwarding).
  `Core/Rules/GroupingRules.swift` rewritten per the contract board + brief: `isDismissed` now
  keys the "crossed-off row returns" check on `workingSince > crossedOffAt` (or an open request),
  NOT `updatedAt` — `updatedAt` moves on every step of ongoing work, so the old rule brought a
  working agent straight back on the very next poll after Johnny crossed it off; `workingSince`
  only moves when a genuinely new stretch of work starts. `workingSince == nil` stays hidden
  (brief: "it stays hidden"). `visibleGroups`'s group-level cross-off applies the same rule to
  "any member". `orderedGroups` now buckets by state across the WHOLE group (0 asking — oldest
  open request's `createdAt` first, 1 working, 2 failed, 3 idle, 4 done/other) instead of only
  "has an open request or not"; ties keep the feed's own order (an enumerated+offset stable sort)
  so nothing reshuffles between polls when nothing material changed. `doneEarlierGroups` now
  accepts `.idle` alongside `.done` (not just `.done`), uses the LATEST `updatedAt` across the
  whole group as "last change" (one stale agent doesn't collapse a group another member just
  touched), and a `.failed` member always disqualifies a group, however old. `recentGroups` and
  `doneEarlierGroups` both guard `!agents.isEmpty` explicitly so a group with an empty `agents`
  array can never surface as a blank row or feed an `allSatisfy` vacuous-true bug. All five public
  `GroupingRules` signatures and `FeedStaleness.linkState`'s signature are unchanged (board
  decision, queen 14:48:21).
  `Agent HuddleTests/FeedTests.swift`: rewrote the dismissal tests that pinned the old
  `updatedAt`-based behaviour (now pinned to `workingSince` instead, plus a test proving
  `updatedAt` alone no longer brings a row back); added coverage for the group-level "any member"
  rule, the new 5-bucket order (including the asking-bucket oldest-first tie-break and a
  same-bucket-stays-stable-across-polls check), done-earlier's idle/failed/last-change rules, the
  empty-`agents` defensive case, `RedirectPolicy`, `FeedResponseRules`, and every `FeedClient`
  branch (success, 401-retry-then-success, 401-twice-signed-out, 404, 5xx, network error, HTML
  body, version>1, undecodable body, token-provider-throws). 68 (round-2 baseline) -> 98 (30 new).
- Current state: `bash Tools/test.sh` 98/98 (was 68), `bash Tools/test-server.sh` 3/3 unaffected,
  `swiftc -parse` on `App/Feed/URLSessionTransport.swift` clean. No new `.swift` files added
  (helpers/types live inside the four owned files per the shared rules); only the claimed
  footprint touched. Not yet pushed/CI'd — next step.
- Next steps: push, dispatch Mac CI, confirm `Executed N tests` = 70 (shared baseline mentioned in
  the brief) + this lane's additions, confirm build gate green, report SHA/run id/count.
- Blockers: none. Nothing posted on the board (14:47:52-14:56:10) touches this lane's footprint;
  `detail` and `shell` are already CI-green and didn't change anything I own.

## 2026-12-25 15:10 — lane core — all 17 PM-found defects fixed
- What changed (`App/HuddleStore.swift`, `App/AgentHuddleApp.swift`, `App/AppSettings.swift`,
  `UI/HuddleRoot.swift`, `Core/Demo/DemoTeam.swift`, `Core/Store/*`): (1) `handleKey` scopes to
  what's on screen — `.team(groupId)` searches only that team's own agents
  (`ActiveRequestRules.firstRequesting`), never the first request of any group. (2) `allow`/`deny`
  do nothing unless `AllowDenyRules.canAllow`/`canDeny` says so (binding board contract), and
  every key/button is ignored while that request's outcome is `.sending`. (3) the key monitor
  ignores keys when the first responder is an `NSTextView` or ⌘/⌃/⌥ is held (MIT
  `handleKeyDown`); Escape keeps a non-empty text field, else closes the panel. (4) answered
  request ids are remembered (`AnsweredRequestFilter`) and filtered out of every poll until the
  feed itself stops listing them, so an answered card can't reappear and re-fire `onNewRequest`.
  (5) polling skips a tick while one is in flight instead of cancelling it, and surfaces
  `.stale(since:)` (`FeedStaleness`) after 30s with no success even while a fetch is still
  outstanding. (6) errors show `error.localizedDescription`; a `SignedOutError` protocol
  (`Core/Store/PollingRules.swift`) maps either lane's "not signed in" case to
  `LinkState.signedOut` — `SessionControllerError` conforms via an extension in
  `AgentHuddleApp.swift`. (7) the link line's one button calls `refreshNow()` for Retry,
  `signInAction` for Sign in (opens Settings instead with no URL saved). (8)
  `HuddleStore.configure(feedSource:responder:)` + `connectionChanged` rebuild services and swap
  them into the SAME store (no restart); `dashboardURL`'s setter and a new `demoMode` get/set
  (passthrough to `AppSettings.showDemoOverride`, auth lane's need) both trigger it.
  `AppSettings.demoMode` is now legacy/inert so `SessionController.signOut()`'s write can never
  silently flip a saved-URL app back into the demo team. (9) `AppDelegate` conforms
  `NSPopoverDelegate`; `popoverDidClose` calls `setPanelOpen(false)` (an outside-click close
  previously never did). (10) the attention/finished sounds only play when `store.soundOn`; the
  finished notification only posts when the menu bar is hidden. (11) ⌃⌥A (`hotKeyPressed`,
  distinct from a manual click's `togglePopover`) focuses an open-but-unfocused panel instead of
  closing it; only closes when open AND focused. (12) `FeedDiff` no longer traps on a duplicate
  agent id (`Dictionary(_:uniquingKeysWith:)`). (13) `dismiss(_:)` timestamps cross-offs with
  `feed.generatedAt` (the feed's own clock), not the Mac's wall clock. (14) `DemoTeam`: the video
  render request now attaches to `Polish · Watch Videos` (was `Idea Scout`); every PM has its own
  steps/terminal matching its own row instead of one shared "render the hook" template; members
  have real names (`Dev · Render`/`Captions`/`Scoring`/`Drafting`, not `Dev 1`); `workingSince` is
  set for every `.working` agent. (15) `assignColors` lists every PM id (list order) before any
  member id, so the four video rows land on blue/pink/orange/purple as in the reference video.
  (16) `Tools/run-app.sh <variant>` launches with `HUDDLE_DEMO=<variant>` via `open --env`;
  `RUN_LOCAL.md` documents each one. (17) a short bottom fade (`OverflowRules.showsFade`) hints
  there's more to scroll once content is taller than the panel.
- Current state: `bash Tools/test.sh` 84/84 (was 68; +16 new tests across `StoreRulesTests`/
  `DemoTeamTests`, one per fixable pure-function defect), `bash Tools/test-server.sh` 3/3
  unaffected. `swiftc -parse` clean on every touched App/UI file (syntax only — no Mac compiler
  here). Board: posted `contract`s for the new `HuddleStore.demoMode` seam and
  `connectionChanged` wiring (auth lane's two open asks), and a `gotcha` confirming the answer
  lane's `error.localizedDescription` fix landed in this same commit.
- Next steps: push, dispatch Mac CI on this branch, confirm green + `Executed 84 tests`, report
  SHA/run id.
- Blockers: none.

## 2026-12-25 14:50 — PM (Johnny5), review of round 2
- What changed: contract pins before the lanes start. `HuddleAgent.working_since` (crossed-off rows need it), `RequestResponder` returns an `AnswerReceipt`, `HuddleStore.staleAge` (age of the feed, not of the row) and `connectionChanged`. The `AnswerSocket` stub now throws instead of reporting an unsent answer as allowed.
- Current state: PM re-ran the test and server gates; ready to merge to `main` once CI is green on this commit.
- Next steps: merge, then nine lanes through the harness. Lane `core` owns the shared store and app-delegate fixes found in this review.
- Blockers: none.

## 2026-12-25 — scaffold round 2 fix — SnapshotRunnerTests `@MainActor` isolation
- What changed: CI run 51800696520 (head e83d487) failed Build: 3 errors, `call to main
  actor-isolated static method 'isBlank' in a synchronous nonisolated context`
  (`SnapshotRunnerTests.swift:15,16,20`). `SnapshotRunner` is `@MainActor` but its XCTest callers
  are plain (non-actor) test methods. Fix: marked `isBlank`/`colorsApproximatelyEqual`
  `nonisolated` — they're pure pixel math on an already-in-hand `NSBitmapImageRep`/`NSColor`, no
  `HuddleStore`/AppKit-main-thread state, so isolation was never needed.
- Current state: Linux gate unaffected (68/68, this file's body never compiles on Linux). This
  is round-2 CI round 2 (round-1's own first CI round, `scaffold-round2.md`'s PM review, needed
  one fix too — same actor-isolation class of bug, now a documented gotcha in MEMORY.md).
- Next steps: push, dispatch, wait, confirm green + matching test count, download snapshots,
  write the A-G report.
- Blockers: none.

## 2026-12-25 — scaffold round 2 — items A, B, C, E, F, G (App/UI layer + docs + claims)
- What changed: `App/AppSettings.swift` (NEW, item A): `UserDefaults`-backed, injectable suite;
  `demoMode` defaults TRUE until a dashboard URL is saved, so `Tools/run-app.sh`'s normal launch
  now shows the demo team (previously an empty signed-out panel — the bug this review opened
  with). `App/HuddleStore.swift` rewritten (item B): a real feed loop (`start`/`stop`/
  `setPanelOpen`/`refreshNow`, `PollingRules` 3s/10s), `FeedDiff`-based new-request/finished
  events, visible `AnswerOutcome` (`sending`/`sent(label)`/`alreadyAnswered`/`failed`) replacing
  the old `try?`-swallowed `respond`, `dismiss(group:)`/`dismiss(agent:)` as one `[String:
  Double]` (id -> time crossed off, `GroupingRules` rewritten to match), `back()` using
  `NavigationRules` (single-member group -> list, else -> team), `QueueRules`-backed
  `focusedRequest`/`moveInQueue`, `otherAnswers` free text, list/team-level `handleKey`,
  `ColorAssignment`-backed `robotColor(for:)` stable across list/team/detail, and an injected
  `jumpOpener` (`store.jump(to:)` never opens anything in tests/CI). `App/AgentHuddleApp.swift`
  rewritten (item C): `showAttention` never calls `PanelFocus.focus` and never changes the route
  if already showing an open request; opens the LIST (not detail); real ⌃⌥A constants
  (`kVK_ANSI_A`, `controlKey | optionKey`); the MIT `robotGlyph` template image (lime tint on
  attention) replaces the emoji; constructs `KeychainTokenStore`/`FeedClient`/`AnswerSocket` from
  `AppSettings` once demo mode is off and a URL is saved, via the new `App/Auth/SessionController.swift`
  seam (`signIn`/`signOut`/`validAccessToken() async throws`, owned by the auth lane).
  `App/Feed/URLSessionTransport.swift` (NEW, feed lane claim extended in claims.json): a real
  `HTTPTransport` over `URLSession`. `UI/Components.swift` (item E): restored the MIT
  `phaseAnimator` bounce/sweep, frozen via a new `huddleFreezeAnimations` environment key only
  `SnapshotRunner` sets; `ProgressRow` numbers lime / word faint, never repeats the state word
  once real progress exists; added `NoteField`/`KeyHints` (ported from the MIT
  `RequestPanels.swift`). `UI/HuddleRoot.swift` (item G): one link line under the header for
  `signedOut`/`stale`/`failed` with one button, from the new `Core/Store/LinkLineText.swift`.
  `UI/List`, `UI/Detail`, `UI/Requests`, `UI/Settings` updated for the new contract (`choices`/
  `question`/`multiSelect`/`hasJobs`, no more `HuddleQuestion`), `store.robotColor(for:)`, the
  lime outline now on team/detail too, hidden crossed-off members, `AnswerOutcomeLine`, a
  `.unknown`-kind card with only "In Slack". `App/SnapshotRunner.swift` rewritten (item F): four
  new screens (`permission-detail`, `team-request`, `settings-connected`, `link-failed`), sizes
  each PNG to its actual content (`NSHostingController.fittingSize`, two-pass layout) instead of
  a fixed 340x560, and a real pixel-sampling blank check (`isBlank`, proven in
  `SnapshotRunnerTests.swift`, guarded `#if canImport(HuddleCore)` so it only compiles/runs on
  Mac). `docs/design/feed-contract.md`/`answer-path.md` updated to match item D's contract
  rewrite (committed in the prior round-2 commit); `docs/design/link-probe.md` gained the
  sign-in facts section. `claims.json` updated: feed lane's claim extended to `App/Feed/`.
- Current state: `bash Tools/test.sh` 68/68, `bash Tools/test-server.sh` 3/3,
  `gen_xcodeproj.py` 60 app + 11 test files (was 49+9), `pbxcheck.py` clean, `harness doctor
  --save` unchanged (still 68). Nothing built on a Mac since this batch — next step is push +
  dispatch CI on the new head.
- Next steps: push, dispatch CI, read jobs/logs/test-count, fix any round found, download the
  13 snapshots to `agent-huddle-work/snapshots/scaffold2/` and look at them next to
  `docs/reference/sheet.jpg`, then write the A-G report.
- Blockers: none.

## 2026-12-25 — scaffold dev round 2 — item D (contract) + B's pure Store helpers + E's StatusText
- What changed (PM review `scaffold-round2.md` @ 9e5c423): read `/opt/hermes/tui_gateway/contracts/canonical.py`
  (`ClarifyRespondParams`), `canonical_sessions.py` (`CanonicalApprovalParams`,
  `CanonicalPendingPrompt`), `gateway/session_pending_controls.py`, `approval/clarify_gateway.py`
  (read-only, never touched the running gateway). Rewrote the contract to match:
  `HuddleRequest` gains `choices: [String]`, `question: String?`, `multiSelect: Bool`,
  `hasJobs: Bool`; dropped the invented `questions: [HuddleQuestion]` (the real wire is one
  request = one question, or none). Deleted `QuestionOption`/`HuddleQuestion` (no longer map to
  anything real). `RequestKind` gains `.unknown` (unrecognised kind strings now decode there,
  never `.question` — a `.question` fallback would let the user "answer" something invented).
  `RequestAnswer` collapsed to `.choice(String)` / `.multiChoice([String])` (Allow/Deny are both
  just picking one of the prompt's own `choices`; no more separate deny-note state).
  `AnswerFrames` rewritten to the real `approval.respond`/`clarify.respond` shapes (`session_id`,
  `execution_generation`, `prompt_id`, `choice`/`answer`, a JSON-RPC `id`); missing
  `session_id`/`execution_generation` now `throw` (`AnswerFrameError`) instead of silently
  sending `""`/`0`. Multi-select answer is the gateway's own JSON-array-string encoding
  (`AnswerFrames.encodeMultiSelect`, matches `approval/clarify_gateway.py:217-234`). New
  `Core/Contract/StoredSession.swift` (access/refresh token, expiry, provider, user_id, login_id)
  replaces the three-value tuple `TokenStore` used. `PKCE.authorizeURL` gains `state`;
  `PKCE.challenge(for:)` now `throws` (`PKCEError.challengeNotImplemented`) instead of returning
  the verifier unchanged (that looked finished and was cryptographically wrong).
  `FeedClient.tokenProvider` is now `async throws -> String`. `RequestRules` (requests lane) and
  `GroupingRules` (feed lane) rewritten onto the new shapes; `GroupingRules`'s dismissal is now
  one `[String: Double]` (id -> time crossed off) covering both groups and agents, with the
  return-when-working-or-has-a-request rule (item B.4, tested). New PM-owned `Core/Store/`:
  `PollingRules`, `FeedDiff`, `QueueRules`, `ColorAssignment` (ported from the MIT
  `HuddleStore.assignColors`), `NavigationRules`, `AnswerOutcome`/`AnswerResultText`,
  `LinkLineText` — the pure helpers `App/HuddleStore.swift` needs for items B/G (not written yet
  this commit). New `Core/Presentation/StatusText.swift` (item E): the one lower-case,
  video-verbatim source (`needs permission`, `asks a question`) `RowText` and `DetailText` both
  now delegate to. `DemoTeam` rewritten: attention variants (`permission`/`question`/`queue`/
  `long`) now return the full 8-group list with the request attached to the matching row (item
  F.1), and every member gets its own distinct steps/terminal/progress instead of a copy of its
  PM's.
- Current state: `bash Tools/test.sh` 68/68 (was 17), `harness doctor --save` updated
  `baseline.tests` 17 -> 68, `build` still the one committed `known_failure` (darwin-only). Every
  new/changed Core file has real tests (`ContractTests`, `DemoTeamTests`, `AnswerTests`,
  `AuthTests`, `RequestRulesTests`, `FeedTests`, `RowTextTests`, `DetailTextTests`, new
  `StoreRulesTests`). Nothing in App/UI updated yet — this commit is Core-only, so the app does
  not compile against it yet on a Mac (next commits: `App/HuddleStore.swift` rewrite, then
  App/UI call sites).
- Next steps: B (HuddleStore rewiring), A (AppSettings + demo-by-default), C (AppDelegate), E
  (Components look fixes), G (link line in HuddleRoot), F (snapshot variants + sizing + blank
  check), then docs/claims/CI.
- Blockers: none.

## 2026-12-25 16:25 — scaffold dev — CI GREEN (run 51796147442, head 41cd78e)
- CI result: `build-test` job SUCCEEDED on `MacBook-Pro-agenthuddle`. Build: `** TEST BUILD
  SUCCEEDED **`. Test: `Executed 17 tests, with 0 failures` (matches `baseline.tests: 17` — the
  three distinct `Executed N tests` lines, 7/10/17, are per-suite/per-bundle totals from the same
  17 methods). Server plugin tests: `3 passed, 0 failed`. App opens: still running after 8 s,
  headless (no window/status item), then killed by its own PID only. Snapshots: all 9 PNGs
  written (`list`, `team`, `detail`, `permission`, `question`, `queue`, `long`, `empty`,
  `settings`), none missing/blank. Downloaded to
  `/opt/data/projects/agent-huddle-work/snapshots/scaffold/` and reviewed with vision: every
  screen renders fully (no clipping/overlap/missing elements); real defects found: (1)
  `ProgressRow`'s label said "Idle" for `.needsPermission`/`.asksQuestion`/`.failed` agents
  (contradicted the status line above it) — fixed below; (2) all demo agents share the same
  canned steps/terminal (`DemoTeam.demoSteps`/`demoTerminal` helpers), so a step/terminal mismatch
  across different demo variants is expected scaffold behaviour, not a bug — a lane building the
  real feed won't inherit this since real data isn't templated; (3) PNGs have white bands above
  and below the panel (render frame is a fixed 340x560, taller than the actual popover content —
  cosmetic, not a functional defect).
- What changed after the green run: `UI/Components.swift`'s `ProgressRow` now shows "Needs
  permission"/"Asks a question"/"Failed" instead of a misleading "Idle" for those states (defect
  1 above). This is a one-line-risk, PM-owned shared-file fix; pushing it as CI round 4 to get a
  final head SHA that is both green AND free of this known defect.
- Current state: everything in `Done means` is satisfied except re-confirming green on this
  exact fix's SHA (in progress).
- Next steps: wait on the round-4 run, confirm `Executed 17 tests` + green, note the final SHA,
  write the final report.
- Blockers: none.

## 2026-12-25 16:15 — scaffold dev
- What changed: fix CI round 2's only failure. `.github/workflows/ci.yml`: Build and Test steps
  now pass `-derivedDataPath .build/xcode` (same path `Tools/run-app.sh`/"App opens"/"Snapshots"
  already expect) — without it xcodebuild used the default `~/Library/Developer/Xcode/DerivedData/...`
  location, so "App opens" couldn't find the built binary ("binary not found at
  .build/xcode/Build/Products/Debug/Agent Huddle.app/...").
- Current state: CI run 51795950038 (head `dd5928e`) — Build SUCCEEDED, Test green (`Executed 17
  tests, with 0 failures` — matches `baseline.tests`), Server plugin tests green (3 passed), then
  "App opens" FAILED on the missing-binary path above; "Snapshots" never ran (job stopped). This
  is CI round 3 after the derived-data-path fix; Linux gate unaffected (no Swift source changed).
- Next steps: push, dispatch, wait, confirm App opens + Snapshots actually run and stay green,
  download the snapshots artifact and look at every PNG.
- Blockers: none.

## 2026-12-25 16:05 — scaffold dev
- What changed: fix CI round 1's only build error. `App/SnapshotRunner.swift`: marked the whole
  `enum SnapshotRunner` `@MainActor` and switched its delay from `DispatchQueue.main.asyncAfter`
  to `Task { @MainActor in try? await Task.sleep(...) }` — a `DispatchQueue`/bare `Task` closure
  is NOT automatically main-actor-isolated even when it runs on the main queue, so the previous
  code's calls into `HuddleStore()` / `store.feed` / `store.route` (all main-actor-isolated) were
  18 compile errors ("main actor-isolated property 'X' can not be mutated from a nonisolated
  context"), all confined to this one file (checked the full run's uploaded logs — no other
  errors anywhere).
- Current state: CI run 51795749658 (head `bcb940c`) — `build-test` job FAILED at the `Build`
  step on exactly those 18 errors; every other step never ran. Fixed locally, Linux gate still
  17/17, `gen_xcodeproj.py` unchanged (same file set). This is CI round 2.
- Next steps: push, dispatch, wait on the new head SHA's run, read jobs + `Executed N tests`,
  look at the snapshots artifact once green.
- Blockers: none.

## 2026-12-25 15:40 — scaffold dev
- What changed: `.harness.json` (`test`=`bash Tools/test.sh`, `server`=`bash Tools/test-server.sh`,
  `build`=xcodebuild, `platform.build: darwin`, `known_failures: ["build"]`, branch base/integration
  `main`, `append_only` handoff.md+MEMORY.md, `baseline.tests: 17`) — `harness doctor --save` run,
  red gate matches committed known_failures, nothing changed (already correct). `.github/workflows/ci.yml`
  (push to main+scaffold, workflow_dispatch, cancel-in-progress: true, runs on
  `[self-hosted, macOS, johnny-mac]`): generated-project check, Build, Test, Server plugin tests,
  then "App opens" (`HUDDLE_CI_HEADLESS=1 HUDDLE_DEMO=1`, launches the binary directly — not
  `open`/`run-app.sh` — so the PID is known and ONLY that PID is killed afterward, never a
  name-based `pkill` that could hit a copy Johnny is running himself), then "Snapshots"
  (`HUDDLE_CI_HEADLESS=1 HUDDLE_SNAPSHOT_DIR=...`, uploaded as artifact `snapshots`). Every step
  posts a commit comment and survives the runner sleeping mid-job (build-log always uploaded).
  `AgentHuddleApp.swift`: `HUDDLE_CI_HEADLESS` now short-circuits `applicationDidFinishLaunching`
  before any status item/popover is created — CI's two runtime checks are provably invisible on
  Johnny's own screen. `docs/design/feed-contract.md` (full JSON example matching the Swift test
  fixture verbatim) and `docs/design/answer-path.md` (the /api/ws frames, who builds what, what's
  unproven). RUN_LOCAL.md / MEMORY.md updated with verified commands and the real repo layout.
  `/opt/data/projects/agent-huddle-work/briefs/claims.json` written (8 disjoint lane slices).
- Current state: `bash Tools/test.sh` 17/17, `bash Tools/test-server.sh` 3/3, `pbxcheck.py` clean,
  `harness doctor --save` clean (test/server PASS, build FAIL matches known_failures) — all on
  this Linux box. Nothing built on a Mac yet; this is the last scaffold commit before the first
  CI dispatch.
- Next steps: push, dispatch `ci.yml` on `scaffold`, wait on the run by head SHA, read the result,
  fix and re-push if red, download+look at the `snapshots` artifact once green.
- Blockers: none; first real risk is whatever the Mac compiler finds that `-parse` on Linux
  cannot (AppKit/SwiftUI/Carbon API usage was written from idioms proven in
  `PlaylistDJTools`/the MIT `oss-ref`, but none of it has compiled on a real Xcode yet).

## 2026-12-25 15:20 — scaffold dev
- What changed: `Tools/test.sh` (green on Linux: `SUMMARY: 17 passed, 0 failed`), `Tools/run-app.sh`,
  `Tools/ci_comment.py`, `.vscode/{launch,tasks,settings}.json`, `THIRD_PARTY_NOTICES.md` (full
  MIT text + copyright line from `oss-ref/LICENSE`, upstream repo + commit `00d7efb`).
  `Server/huddle/dashboard/{manifest.json,plugin_api.py}` (stub `GET /feed` returns an empty,
  contract-valid `HuddleFeed` JSON — snake_case, `version` 1, real `generated_at`).
  `Server/huddle/tests/test_plugin_api.py` (mounts the router in a bare FastAPI app, per the
  xcode-project-from-linux skill's rule that a 401 from the real gateway proves nothing about a
  route). `Tools/test-server.sh` (auto-creates `Tools/.server-venv` with fastapi/httpx/pytest if
  the system python lacks them, prints `SUMMARY: N passed, M failed`) — green: 3/3.
- Current state: `bash Tools/test.sh` 17/17 green, `bash Tools/test-server.sh` 3/3 green, both on
  this Linux box. Xcode project generated and `pbxcheck.py`-clean (previous entry); nothing built
  on a Mac yet.
- Next steps: `.harness.json`, `.github/workflows/ci.yml`, `docs/design/feed-contract.md` +
  `docs/design/answer-path.md`, `claims.json`, RUN_LOCAL.md/MEMORY.md updates, `harness doctor
  --save`, then push and dispatch the first Mac CI run.
- Blockers: none.

## 2026-12-25 15:05 — scaffold dev
- What changed: `Tools/gen_xcodeproj.py` (copied + constants changed: app `Agent Huddle`, tests
  `Agent HuddleTests`, module `Agent_Huddle`, bundle id `com.collabcoders.AgentHuddle`, team
  `599267FNH5`, macOS 14.0, Swift 5 mode, version 0.1.0, `INFOPLIST_KEY_LSUIElement = YES`,
  sandbox off). Ran it: generated `Agent Huddle.xcodeproj/project.pbxproj` (49 app sources, 9
  test sources, 0 resource folders) + shared scheme `Agent Huddle.xcscheme` (build+test both
  targets). `pbxcheck.py` against the generated project and PlaylistDJTools' as a reference:
  0 dangling refs, 0 missing file refs, build-setting diff is empty except our intentional
  `INFOPLIST_KEY_LSUIElement`.
- Current state: project file generated and self-checked; still unbuilt by real Xcode (no Mac
  run yet). Linux Core gate unchanged, 17/17.
- Next steps: `Tools/test.sh`/`run-app.sh`/`ci_comment.py`, `.vscode/*`, `THIRD_PARTY_NOTICES.md`,
  `Server/huddle` plugin stub + `Tools/test-server.sh`, `.github/workflows/ci.yml`, docs
  (`feed-contract.md`, `answer-path.md`), `claims.json`, `.harness.json`, `harness doctor --save`,
  then push and dispatch the first Mac CI run.
- Blockers: none.

## 2026-12-25 14:45 — scaffold dev
- What changed: App + UI layer. `App/HuddleStore.swift` (@MainActor ObservableObject: feed,
  linkState, `HuddleRoute` navigation list→team→agent→settings, dismissedIds, picks/denyNotes,
  sound/compact; all decisions delegate to `GroupingRules`/`AttentionRules`/`RequestRules`).
  `App/AgentHuddleApp.swift` (`@main` entry + `AppDelegate`: status item, transient popover
  holding `HuddleRoot`, no Dock icon, demo team on launch). `App/SnapshotRunner.swift`
  (`HUDDLE_SNAPSHOT_DIR`: renders list/team/detail/permission/question/queue/long/empty/settings
  offscreen to 2x PNGs, exits non-zero on any missing/blank one). Shell/Auth/Answer app stubs
  (`App/Shell/{HotKey,KeyMonitor,PanelFocus,Notifier,Sound}.swift`,
  `App/Auth/{LoopbackListener,BrowserOpener,KeychainTokenStore}.swift`, `App/Answer/AnswerSocket.swift`)
  — real call sites, no-op bodies where the real OS wiring is each lane's job.
  `UI/HuddleRoot.swift` + `UI/Components.swift` ported from the MIT source onto our contract
  types (shared, PM-owned). Per-lane screen stubs: `UI/List/*` (ListHeader, GroupListScreen,
  GroupRow, TeamScreen, DoneEarlierRow), `UI/Detail/*` (DetailHeader, Checklist, TerminalPanel,
  DetailScreen), `UI/Requests/*` (RequestCard, PermissionCard, QuestionCard, QueueBar),
  `UI/Settings/SettingsScreen.swift`.
- Current state: not yet buildable by Xcode (no generated project yet — next step). Brace/paren
  balance checked in Python for every new file; Core gate (`swift test`) still 17/17 on Linux
  (App/UI files aren't part of the Linux package, by design — AppKit/SwiftUI only compile on
  the Mac). Nothing here has been built or run on a Mac yet.
- Next steps: `Tools/gen_xcodeproj.py` + generated `.xcodeproj` + shared scheme, `pbxcheck.py`
  clean, `Tools/test.sh`/`run-app.sh`/`ci_comment.py`, `.vscode/*`, `THIRD_PARTY_NOTICES.md`,
  `Server/huddle` plugin stub + `Tools/test-server.sh`, `.github/workflows/ci.yml`, docs
  (`feed-contract.md`, `answer-path.md`), `claims.json`, `.harness.json`, `harness doctor --save`.
- Blockers: none; the first real risk check is the Mac CI build, which needs the generated
  project first.

## 2026-12-25 14:22 — scaffold dev
- What changed: lane-owned Core rule/presentation stub files with final signatures and plain
  bodies: `Core/Presentation/RowText.swift` (list), `Core/Presentation/DetailText.swift` (detail),
  `Core/Rules/RequestRules.swift` (requests), `Core/Rules/AttentionRules.swift` (shell),
  `Core/Rules/GroupingRules.swift` (feed), `Core/Auth/PKCE.swift` + `NativeToken` (auth),
  `Core/Feed/FeedClient.swift` + `HTTPTransport`/`FeedStaleness` (feed), `Core/Answer/AnswerFrames.swift`
  (answer). One EMPTY `XCTestCase` per lane (`RowTextTests`, `DetailTextTests`, `RequestRulesTests`,
  `AttentionRulesTests`, `AuthTests`, `FeedTests`, `AnswerTests`) — placeholders for each lane to
  fill in, contribute 0 tests today.
- Current state: `swift test --package-path Tools/CorePackage` still green, 17/17 (unchanged —
  the new test classes are intentionally empty). No file here belongs to two lanes.
- Next steps: App/UI layer (AgentHuddleApp, HuddleStore, Shell/Auth/Answer app stubs, UI
  List/Detail/Requests/Settings stubs, HuddleRoot/Components ported from the MIT source),
  generated pbxproj, Server/huddle plugin stub, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 14:12 — scaffold dev
- What changed: `Core/Demo/DemoTeam.swift` — deterministic `HuddleFeed` builder from an injected
  `now`, matching the MIT reference's `Demo.swift` variants via `HUDDLE_DEMO`
  (unset/`1`/`permission`/`question`/`queue`/`long`/`empty`). Default variant: the four video-spec
  rows verbatim, plus one failed group, one idle group, two groups done >1h ago (8 groups total,
  PM first in every group). `DemoTeamTests.swift`: 10 tests, one per variant plus determinism.
- Current state: `swift test --package-path Tools/CorePackage` green, 17/17.
- Next steps: Presentation/Rules/Auth/Feed/Answer lane stub files + empty XCTestCase per lane,
  then the App/UI layer, generated pbxproj, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 14:05 — scaffold dev
- What changed: Core contract types (`Agent Huddle/Core/Contract/*.swift`): AgentRole, AgentState,
  StepKind/StepState, HuddleStep, HuddleProgress, TerminalSnapshot, QuestionOption/HuddleQuestion,
  HuddleRequest (+RequestKind), HuddleAgent, HuddleGroup/HuddleFeed, RequestAnswer, LinkState,
  FeedSource/RequestResponder/TokenStore protocols. All Codable/Equatable/Sendable with explicit
  public init, snake_case CodingKeys, unknown-enum-string fallback. `Tools/CorePackage` wired up
  (symlinks to `Agent Huddle/Core` and `Agent HuddleTests`), module `HuddleCore`.
  `Agent HuddleTests/ContractTests.swift`: 7 tests incl. a decode of the full feed-contract example
  (embedded as a fixture string, to be mirrored in `docs/design/feed-contract.md`).
- Current state: `bash`-equivalent `swift test --package-path Tools/CorePackage` green, 7/7, on
  the Linux toolchain. No app/UI code, no generated Xcode project, no CI yet.
- Next steps: Demo/DemoTeam.swift, then the Presentation/Rules/Auth/Feed/Answer lane stub files
  + their empty test classes, then the App/UI layer, generated pbxproj, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 13:29 — PM (Johnny5)
- What changed: Johnny installed the Mac runner (`MacBook-Pro-agenthuddle`, GitHub API: online, label johnny-mac). RUN_LOCAL.md + MEMORY.md updated. The no-argument install worked with the Keychain token, so the previous entry's token-page route is not needed.
- Current state: no app code, no CI run yet.
- Next steps: scaffold by one standard dev, then the harness run.
- Blockers: none.

## 2026-12-25 13:28 — PM (Johnny5)
- What changed: RUN_LOCAL.md step 2 now installs the runner with a one-hour registration token from the repo's settings page; the Keychain token path was refused (401) on 2026-12-03.
- Current state: runner not installed yet (0 runners on the repo).
- Next steps: Johnny runs RUN_LOCAL.md steps 1-2; then PM confirms it is online and continues with the scaffold.
- Blockers: Mac builds wait for the runner.

## 2026-12-25 13:50 — PM (Johnny5)
- What changed: docs only. MEMORY.md and the link probe now name the dashboard plugins already enabled on the VPS that overlap the feed (`founder-os`, `org-console`, `harness`); the feed lane must reuse or extend one before adding `huddle`.
- Current state: unchanged, nothing to run yet.
- Next steps: as in the entry below.
- Blockers: none.

## 2026-12-25 13:40 — PM (Johnny5), #brainstorming thread 1798203876.507289
- What changed: Project created. Docs only, no app code yet: design with decisions D1–D12 (`docs/design/2026-12-25-agent-huddle.md`), link probe findings (`docs/design/link-probe.md`), the reference video read frame by frame (`docs/reference/`), MEMORY.md with every decision from the thread, RUN_LOCAL.md, AGENTS.md, `Tools/install-ci-runner.sh`. Moved to home channel C0D017UCTS9 (#agent-huddle) on Johnny's word; building continues there through the harness.
- Current state: nothing to run yet. Link probe: the route is the Hermes dashboard URL with Johnny's sign-in (native PKCE is advertised) plus a read-only plugin; three items unproven (real sign-in from his Mac, answering a Slack-started session's prompt from a second client, plugin mount without a restart).
- Next steps (in the home channel):
  1. Johnny runs the Mac runner install for this repo (RUN_LOCAL.md). Until it is online no Mac build can run.
  2. Scaffold by one `standard` dev: repo shape per MEMORY.md conventions, Core contract types + stubs + demo team, generated project, `Tools/test.sh`, `Tools/run-app.sh`, `ci.yml`, `.vscode/launch.json`, `.harness.json` (`harness doctor --save`), `THIRD_PARTY_NOTICES.md`. One stub file + one empty test class per lane.
  3. Harness run, lanes in parallel: list + team screen, detail screen, request cards, menu-bar shell (panel, hotkey, sound, notification), sign-in + settings, feed client + grouping rules, VPS feed plugin, and a spike lane for the answer path.
  4. Milestones for Johnny: M1 app opens on his Mac with the demo team and looks like the video; M2 live team list after sign-in; M3 answering from the app.
- Blockers: none for the scaffold on Linux; Mac builds wait for the runner.
