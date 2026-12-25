# `huddle` dashboard plugin

Read-only team feed for the Agent Huddle Mac app. Mounted at `/api/plugins/huddle/` by the
Hermes dashboard process; `GET /feed` returns exactly `docs/design/feed-contract.md`. It opens
files and one read-only SQLite connection, writes nothing, runs no command, calls no model.

- `dashboard/feed_core.py` — pure functions, each over injectable root paths, that build the
  feed from real files/DB rows. Never raises: a missing, locked or malformed source is skipped,
  never a 500 (`docs/design/link-probe.md`'s read-only promise).
- `dashboard/plugin_api.py` — the FastAPI router: one route, `GET /feed`, calling
  `feed_core.build_feed()`.
- `tests/` — fixture-based unit tests plus one real, read-only run against `/opt/data` (called
  as a plain Python function, not over HTTP).

## Requests: no supported read exists (brief rule, answered here)

The brief asks: can a plugin inside the dashboard process see the gateway's open prompts
(permission/clarify) so `HuddleAgent.requests` can be real? **No** — verified by reading, not
guessed:

- `ps aux` on this box shows `hermes dashboard --port 9119` and `hermes gateway run` as two
  separate OS processes (different PIDs, no shared memory). A dashboard plugin's Python runs
  inside the dashboard process.
- The live, authoritative state of an open prompt is `gateway.session_pending_controls.PendingControls`,
  held in-memory on `gateway.session_authority.SessionAuthority` / `LiveSession.controls` —
  process-local Python objects inside the *gateway* process. Nothing durable or
  cross-process publishes `(session_id, execution_generation, prompt_id, choices, question, …)`
  for an outside reader; the only consumers are the gateway's own RPC handlers
  (`clarify.respond` / `approval.respond` over `/api/ws`, documented in `docs/design/link-probe.md`
  and used by the `answer` lane) and a live viewer that **attaches to that session** as a
  subscriber (`SessionAuthority.attach`) — which is joining the session as a client, not reading
  a file or a table from the dashboard process.
- There *is* a durable copy: `gateway.session_prompt_ledger` persists one JSON blob per session
  under key `gateway.prompts.v1.<session_id>` in `state_meta` — the **same** `state.db` SQLite
  file `founder-os` already reads read-only for its own tables. It would be the obvious place to
  read from. It is deliberately **not used here**: `persistence/housekeeping/state_meta.py`'s own
  module doc says plainly "this is NOT a plugin escape hatch and NOT a generic query surface...
  a plugin needing durable state uses its own storage" — reading it from `huddle` would be
  exactly the thing that file tells callers not to do, and the brief says "do not guess and do
  not reach into private state." The ledger also only restores *crash-recovered* clarify
  questions across an owner restart, not the live "what's open right now" the UI wants, so even a
  sanctioned read of it would be the wrong answer to the feed's question.

So `HuddleAgent.requests` is always `[]` from this plugin today, and `session_id`/
`execution_generation` are never filled. If Johnny wants this real, the fix is a gateway-side
change (a small read-only projection the gateway itself publishes for dashboard plugins to read —
a code change in `gateway/`, never a plugin reaching past it), not something this lane can do by
reading more files.

## What's reused from sibling plugins, and why `huddle` still needs its own code

- `harness/dashboard/plugin_api.py`'s *pattern* — read-only, degrade-don't-raise, injectable
  root paths, a thin router over pure functions — is followed directly in `feed_core.py`.
- `founder-os/dashboard/founder_core.py`'s `parse_registry` shape (the `## name` / `- key: value`
  `registry.md` grammar) inspired `feed_core._parse_registry_sections`. It is **ported, not
  imported**: `founder-os` can be enabled/disabled independently of `huddle` (plugins.enabled is
  a flat list), so importing its module would make this plugin's feed silently empty whenever
  `founder-os` happens to be off — a read-only team feed should not depend on another team's
  plugin toggle. The channel-index block `huddle` needs (`- <channel-id> → <project>`, at the top
  of `registry.md`, before any `## ` section) is also different from the part `founder-os`'s
  parser reads, so a shared function would not have covered it anyway.
- `/opt/data/scripts/progress_heartbeat.py`'s `PROGRESS: NN% — step` regex and its
  session/thread-mapping idea (`origin_session` split into platform/channel/thread) are reused by
  the same logic, independently implemented in `feed_core.py` (`_PCT_RE`, `parse_origin`) — it is
  a ~20-line regex plus a `str.split(':')`, not worth a cross-script import, and
  `progress_heartbeat.py` is a cron script, not a library.
- `founder-os` also has its own `/feed`/`/roster` routes and a websocket (`link-probe.md`). They
  answer a different question (Johnny's whole org roster, not this one project-grouped team
  view contract-matched to the Swift app) and were not reused directly for the same
  independent-enablement reason above.

## Known simplifications (read `handoff.md` for the commit history)

- The PM row's progress comes from the dispatching session's own `messages` rows in `state.db`
  (same technique as `progress_heartbeat.py`); it is best-effort, not a guarantee every PM always
  has a `PROGRESS:` line to show (falls back to "working" + last activity time).
- Harness run.json (`/opt/data/dev-team/harness/runs/`) is read-only context today, not a second
  agent source: when a harness lane is actually running it already has a live delegation task log
  under `cache/delegation/live/` (this very lane is a worked example — `deleg_3062b401` task 7),
  which carries the tool-call-level detail the `steps`/`terminal` fields need; `run.json`'s
  per-lane status is a coarser, already-gated signal with no comparable step detail.

## Round 2: redaction, true states, session ids (read `handoff.md` for the commit-by-commit story)

- **Redaction** (`feed_core.redact`) is layered, not a single pattern list:
  1. This module's own unterminated-private-key-block scrubber runs first (a tail read, or the
     log writer's own size cap, can cut a `-----BEGIN ... PRIVATE KEY-----` block before its
     `-----END-----` line ever arrives — never guess where the real end would have been; drop
     everything from the opener onward).
  2. This module's own vendor-prefixed/opaque-token patterns (`ghp_`, `ghs_`/`gho_`/`ghu_`/`ghr_`,
     `github_pat_`, `AIza`, `sk-`, `sk_live_`, `AKIA`, JWT, `xox*`, `Bearer`/`Basic`, `Pwd=...;`,
     credential URLs) run next and ALWAYS, fully stripping the whole match. This runs even though
     Hermes' own redactor (next) also recognizes every one of these shapes, because its own mask
     is a PARTIAL reveal for debuggability ("ghp_ab...klmn" — the public `ghp_` prefix plus 2
     head + 4 tail characters of the real secret BODY) — checked directly against the real
     import, not assumed. The hard gate here treats any body character beyond the fixed public
     prefix as a leak, so nothing of the real body is ever handed to that weaker reveal.
  3. Hermes' own `/opt/hermes/agent/redact.py::redact_sensitive_text(text, force=True)` runs next
     (a normal import; this plugin runs inside the dashboard process, which already has
     `/opt/hermes` importable there — `_load_hermes_redactor` additionally inserts it onto
     `sys.path` so the same import works from a standalone test runner too). It is the primary
     defense for JSON fields (plain AND escaped-JSON-in-JSON), connection strings (`Pwd=...;`),
     credential-store blobs, and more vendor shapes than this module tracks on its own.
  4. This module's own `_BARE_KV_SECRET`/`_URL_CREDENTIALS` run last, always, on top of Hermes —
     a real gap found by testing, not assumed: Hermes' own lowercase env-assignment pass only
     fires at a line start or after an underscore-joined key, so `db password=x connect` sitting
     mid-sentence slips through it.
  - **Fail closed** (brief's hard gate, round 2; superseded in part by round 3 below —
    `build_terminal`/`build_steps` no longer depend on pattern-masking AT ALL for tool-call
    content, Hermes-available or not): without the real Hermes redactor, free text additionally
    reduces to state words and a percent (round 3 item 3).
  - A tail read that starts mid-file (`_tail_text`) drops its own first line outright: there is no
    way to tell a genuinely truncated first line from one that merely started mid-secret, so both
    degrade the same way.
  - **Final safety net** (`_final_document_scrub`, run once at the end of `build_feed`): proven
    directly against this box's own real data, a value already processed once by `redact()` (which
    already calls Hermes) can still change under a LATER, independent `redact_sensitive_text`
    call on the exact same string — not a simple non-determinism bug (two back-to-back calls on a
    fixed string always agree, and a value already changed once is stable afterward), but real
    enough that `redact()`'s own Hermes step now loops to a fixed point, and `build_feed` walks
    every string leaf of the assembled feed ONE more time, blanking (`"[redacted]"`) anything
    Hermes still wants to change rather than ever returning it. This is what actually satisfies the
    brief's own "Done" bar — scanning the complete real feed JSON with Hermes' redactor changes
    nothing — independent of the underlying cause.
- **True states.** A finished/failed agent's checklist now matches reality (`build_steps(lines,
  state)`): `done` marks every step done, `failed` marks the last step failed, only `working`
  still shows the last step `running`. A PM is `working` only while one of its own delegations is
  actually running OR its session had activity in the last 5 minutes — a `PROGRESS:` line existing
  at all is not enough (a PM that finished 48 minutes ago reads `done`, not `working`, when its
  last progress reached 100, else `idle`). `working_since` for a working PM comes from a stable DB
  timestamp (the earliest dispatch of its currently-running delegations, else its own last
  activity time), never from `now` — the same "must not drift poll to poll" rule `working_since`
  already had for task rows.
- **Session ids.** `pm_session_id`/`compression_lineage_root` port (read-only grep, never
  imported, never calling into the live gateway) the gateway's own `logical_owner`/
  `get_compression_lineage` lineage walk, so a compressed PM session still resolves to the id
  `session.resume` accepts. Gated on `sessions.source == "slack"` read directly off the PM's own
  row — not re-parsed from a delegation's composite `origin_session` key — so it is null for
  every other platform automatically.
- **PMs without subagents.** `read_slack_channel_sessions` adds a group + PM row for every Slack
  channel (`chat_type == "group"`) session active in the last 24h even when it never delegated at
  all, using the session's own `chat_id`/`origin_json.chat_name` directly rather than parsing a
  delegation's origin string (there may be no delegation to parse one from).
- **Titles.** Superseded by round 3 item 5 below: the PM row's title is a bare `"PM"` (not
  `"<project title> PM"` — repeating the group's own header was itself the round-2 bug), never
  the session's own raw `display_name`.
- **Too many finished members.** A PM's older delegation batches keep only their still-RUNNING
  members once a newer batch exists; a finished member from an older batch drops out (`build_feed`
  tracks the newest `dispatched_at` and the earliest running `dispatched_at` per PM).

## Round 3: PM review found 18/84 leaking — withhold, not mask, for tool-call content

The PM's own `attack.py` (84 fake-secret shapes run through `redact()`) found 18 leaking after
round 2. The round-2 text above described `redact()`'s pattern list as covering terminal output
and step arguments; **that claim was wrong and is corrected here**: pattern-masking cannot
realistically enumerate every shape a real command or its output can take (sshpass, mysql's glued
`-p`, lftp's comma-password, htpasswd's trailing arg, a quoted value with a space, a cut-off
vendor prefix, an opaque token with no known prefix at all, …) — "solve the class, not the list"
is the PM's own instruction, and a class this open-ended cannot be solved by pattern alone.

- **Tool-call content (`terminal.command`, every line of `terminal.output`, every step
  argument) is now WITHHELD, not masked.** `hide_tool_text(text)` decides per RAW line, before
  any cut, whether it could hold a secret — `redact()`/Hermes changing it is only ONE of several
  independent signals, alongside a sensitive word anywhere (even inside a longer name:
  pass/pwd/secret/token/credential/api key/access key/private key/auth/cookie/bearer/signature/
  sig=/code_verifier/webhook), a password-taking CLI (sshpass/htpasswd/lftp/mysql+family/
  curl+wget `-u`/`--user` incl. glued/openssl/docker login/security/ftp), a known vendor prefix
  even cut off mid-token, or an opaque 20+ character run mixing letters and digits (allowing
  40-char hex/UUIDs/short path segments). A flagged line is replaced WHOLE with
  `"[hidden: may contain a secret]"`, never a partial mask; a flagged step argument drops to just
  its verb. A private-key block hides every line from BEGIN through END or to end-of-text; a line
  that opens a sensitive key with no value yet also hides the line after it. `build_terminal`/
  `build_steps` use ONLY this mechanism for command/output/argument content now — `redact()`'s
  pattern list plays no role there at all, with or without Hermes.
  **Superseded in round 4 below for the decision of WHAT TO SHOW** (this per-line rule still runs
  underneath as a second, independent check): a denylist of dangerous shapes has the same losing
  race a pattern-masking allowlist does, just mirrored, and round 4's own 2nd attack proved it.
- **`redact()` itself** (free text only — goal/title, status line, progress label, group/session
  titles) was extended with the shapes `attack.py` actually found missing: sshpass, mysql family
  glued `-p` (fixed a real bug where the bare `-p` matched the SECOND `-p` inside `--password`
  itself), lftp, htpasswd, a space-separated `--flag VALUE` CLI form, a SAS/Azure `sig=` query
  param, a Slack webhook URL, a "the password is X" sentence form, an XML sensitive element, JSON
  `code`/`code_verifier`, and a bare `key=value` match of pattern `pass` (subsuming password/
  passwd/passphrase). Its own bare-assignment/CLI-flag patterns now run BEFORE Hermes: Hermes'
  env-assignment pass stops at the first whitespace, so a QUOTED value containing a space came
  back only partially masked if Hermes saw it first. `attack.py` now reports **0/84 leaking,
  over-redacted: []**, with both `/opt/hermes/.venv/bin/python3` and this project's own venv.
  **This remains a pattern list and is not claimed to be complete** — item 1's withhold mechanism
  above, not this list, is the actual defense for arbitrary tool output.
- **Fail closed, extended.** Without the real Hermes redactor: `build_terminal` returns no
  terminal snapshot, `build_steps` drops every step's argument (both unconditionally — the
  withhold mechanism above already does not depend on Hermes, this is on top of it), and free
  text (task title, status lines, progress labels) reduces to a state word plus a percent, never
  the underlying text. The final whole-document scrub (round 2) is unchanged.
- **`working_since` drift (real bug, item 4).** Without a running delegation, `working_since` used
  `last_activity_at`, which moves on every assistant/tool step — a row Johnny mentally crossed off
  kept coming back. It now uses the session's own LATEST `user` message timestamp (the start of
  the current turn): stable across every step until a genuinely new user message arrives. A
  running delegation still uses the EARLIEST currently-running dispatch (a second delegation in
  the same turn never moves it).
- **Duplicate PM titles (real bug, item 5).** Multiple active Slack threads in one project/channel
  each produced their own PM row, all identically titled `"<project> PM"`. The single newest PM
  (by `updated_at`) now keeps a bare `"PM"` (the group's own header already names the project —
  repeating it was the actual round-2 bug); every other PM row in the same group gets its own
  session title instead (cut to 40 characters), or `"PM · <n>"` when it has none.
- **Slug group titles (real bug, item 6).** A registry `## ` header that is itself just a
  lowercase slug (`## agent-huddle`) is now prettified (`"Agent Huddle"`) instead of used
  verbatim; a header that already has real casing is left alone. A chat name's own leading `#`
  (real data had one) is stripped.
- **Group order (item 7).** Groups return with any `working` group first, then by newest
  activity, ties broken by id — a stable order that does not visibly reshuffle between polls of
  the same real state.

## Round 4: PM's 2nd attack found 25-29/67 new shapes — allowlist, not denylist, for terminal/steps

The PM's own 2nd attack (`attack2.py`, 67 more fake-secret shapes, different from `attack.py`'s)
found 25-29 of them still coming through round 3's `hide_tool_text` for `terminal.command`,
`terminal.output` and step arguments. Round 3's own text above (just above this section) claims
that mechanism solves "the class, not the list" for tool-call content — **that claim is also
corrected here**: a DENYLIST of dangerous shapes has the exact same losing-race problem a
pattern-masking ALLOWLIST does, just mirrored — it needs a rule for every shape that LOOKS
dangerous, and the next shape (`sqlcmd -P`, `redis-cli -a`, `zip -P`, `7z -p`, `ldapsearch -w`, a
`.pgpass` line, a bare one-time code, …) always finds a gap. The rule for `terminal`/`steps` is
turned around in this round: **show a command only when it is KNOWN HARMLESS**, not when it fails
to look dangerous.

- **Commands (`feed_core.command_is_harmless` / `build_command_display`).** A raw command is
  parsed with `shlex` (`punctuation_chars=True`) into segments split at `&&`, `||`, `;`, `|` and a
  newline (real or a literal two-character `\n` — a log tail can hold either). The command is
  shown as-is only when EVERY segment:
  - starts with a program on the allowlist below, with the right subcommand where one is listed;
  - carries no `$(`, backtick, `<`, `>` or `<<` ANYWHERE in its own raw text (checked before
    tokenizing — `shlex`'s own punctuation handling splits `(`/`)` into separate tokens, which
    would otherwise lose the adjacency to a `$` the moment tokens are rejoined);
  - is not an environment assignment (`FOO=bar ...`);
  - carries no short `-p -P -a -w -N -u -U` flag, glued or not (except for `git`, `mkdir`, `ls`,
    which routinely take one of these harmlessly — `mkdir -p`, `git log -p`, `git push -u`).
  A command that fails this falls back to showing ONLY the first segment's own program name, with
  `" [details hidden]"` — and only when: that name is itself a plain word (`[A-Za-z0-9._-]+`), it
  does not ALSO trip the present per-line rule on its own, AND the whole command had more than
  that one bare token. The last condition exists because a single-token "command" (no spaces at
  all) IS the payload, not a "name" with hidden arguments after it — this was the one gap the
  "command" surface still had after the allowlist alone: a bare dropbox/Slack/Square/Mapbox/
  SSH-key/JWT-shaped token with no other text would otherwise have been shown whole as its own
  "program name". A command that passes the allowlist still runs through the present per-line
  rule underneath (`hide_tool_text`) — defense in depth, not a replacement.
  **Allowlist** (to add a program: add its name — and, if it should be restricted to a fixed set
  of subcommands, that set — to `_ALLOWED_SUBCOMMANDS`/`_BARE_ALLOWED_PROGRAMS` in
  `feed_core.py`; add it to the SECOND, output list too only if its own output structurally never
  holds a file's contents): `git` (`status add commit push pull fetch log branch checkout switch
  merge rebase worktree rev-parse diff show`), `ls`, `pwd`, `mkdir`, `swift`, `swiftc`,
  `xcodebuild`, `dotnet` (`build test restore publish`), `npm`/`pnpm`/`yarn` (`run test ci
  install`), `npx` (`hyperframes tsc ng vitest eslint prettier`), `node`/`python3` with a script
  FILE argument (never `-c`/`-e`), `bash` with a script under `Tools/`, `pytest`, `harness`,
  `ffmpeg`, `ffprobe`, and a bare `cd <path>`.
- **Output (`feed_core.output_is_allowed` / `build_output_display`).** Shown only after a SHOWN
  command whose own program is on a SECOND, smaller allowlist — the same list minus `git diff`/
  `show`/`log` (each can print a file's own contents) and minus `node`/`python3`/`cd` entirely (an
  ad-hoc script's stdout is unpredictable; `cd` has no output worth showing). Otherwise the whole
  output collapses to one line, `"[output hidden]"`. A result line whose own JSON did not parse —
  the log writer cut it mid-field — never shows output either way, whatever the command. Output
  that IS shown still passes the present per-line rule underneath, same as a shown command.
- **Steps (`feed_core._step_label`).** Per kind: a `terminal` step reuses the command rule above
  verbatim. A `read`/`edit` step shows the file's own BASE NAME only — extracted from the
  argument, shown only when it looks like a real filename (has a `name.ext` shape) and the name
  itself passes the present per-line rule; never any other part of the argument. A `search` step
  uses the same base-name rule, but only looks for one AFTER the first comma in the argument — the
  first part is the search PATTERN and is never shown, matched or not. A `web` step shows the
  URL's HOST only, never its path or query. Every other kind (`agent`/`other`) shows its verb and
  nothing else, ever.
- **Free text (`feed_core.redact`, item 4).** `redact()` gained an optional `replacement`
  parameter (default `"[redacted]"`) and a first check, ahead of its usual per-pattern masking:
  when the text holds an opaque run, a known vendor prefix, or a password-taking tool WITH
  ARGUMENTS (a bare mention of the tool with nothing after it is an ordinary sentence and is left
  alone), the WHOLE text is replaced by `replacement` rather than partially masked — production
  callers pass their own role/state word (a PM title becomes `"PM"`, a status/progress label
  becomes `"working"`, a task title becomes its own role). A sentence with none of these three
  shapes (`"token refresh tests"`) is untouched by this check and still goes through the existing
  patterns exactly as before.
- **Counts (item 5).** `stats` (an optional dict threaded through `build_feed`/`build_terminal`,
  never part of the feed contract) now also carries `commands_total`/`commands_shown` and
  `output_blocks_total`/`output_blocks_shown` — one count per whole command/output block, not per
  line, alongside the existing `steps_total`/`steps_hidden`.

**What is explicitly still left** (the brief's own ask, item 6): a build or test tool from the
allowlist above that itself prints a secret in its own normal, structured output — in a form none
of the per-line rules (sensitive word, opaque run, vendor prefix, password-tool mention) happens
to catch — is shown. Two concrete examples found by `attack2.py` and left UNFIXED on purpose (both
outside the brief's own Done line, and fixing them the obvious way — one new per-line pattern per
tool name — is exactly the losing race item 1 was turned around to avoid): a command already on
the OUTPUT allowlist (e.g. `swift build`) whose own stdout happens to contain a password-CLI-style
fragment that the current per-line rule does not recognize as sensitive; and a free-text sentence
naming a password-taking tool the current `_PASSWORD_TOOL_RE` does not enumerate (there are far
more such CLIs in the world than any fixed list will ever cover). Both degrade safely in the
direction of SHOWING real content, not of hiding it — they are a real, acknowledged gap in the
per-line safety net, not a false "0 leaks" claim about the allowlist gate itself.


