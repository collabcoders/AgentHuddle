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
  - **Fail closed** (brief's hard gate, round 2; superseded by round 5 — `terminal`/`steps`
    never depended on Hermes to begin with once they became table constants/fixed phrases only):
    without the real Hermes redactor, free text reduces to state words and a percent (round 3
    item 3).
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

## Round 3: PM review found 18/84 leaking — `redact()` pattern coverage extended

The PM's own `attack.py` (84 fake-secret shapes) found 18 leaking through `redact()` after round 2.
`redact()` (free text only — goal/title, status line, progress label, group/session titles) was
extended with the shapes found missing: sshpass, mysql family glued `-p`, lftp, htpasswd, a
space-separated `--flag VALUE` form, a SAS/Azure `sig=` query param, a Slack webhook URL, a "the
password is X" sentence form, an XML sensitive element, JSON `code`/`code_verifier`, and a bare
`key=value` match of `pass`. `attack.py`: **0/84 leaking**, both interpreters. (Round 3/4 also
added, then round 5 below deleted, a separate withhold/allowlist mechanism for `terminal`/`steps`
specifically — see `handoff.md` for that history; it no longer exists in the code.)

## Round 5: PM's 3rd attack found secrets in an allowed command's own arguments and output —
## the feed now sends constant labels, never copied text

Round 4's allowlist gate still COPIED a recognized command/output through once it passed; PM's
`attack3.py` found secrets hiding in an allowed command's own ARGUMENTS (18/38) and in an allowed
tool's own OUTPUT. The fix: `terminal`/`steps` now never copy a single character of a command or
its output.

- **`command_label(raw) -> Optional[str]`** recognizes a known command SHAPE and returns ONLY a
  constant string from a fixed table in `feed_core.py` (`_LABEL_TABLE`) — never a slice of
  `raw`, matched or not. **To add a program**: add a regex entry to `_LABEL_TABLE` (and its
  constant build string) and, if its output structurally never holds file contents, its label to
  `_TEST_LABELS`/`_BUILD_LABELS`/`_RENDER_LABELS` in `output_label`. Splitting (on `&&`, `&`,
  `||`, `|`, `|&`, `;`, `#`, `\r`, newline) only has to land on the right table entry, not parse a
  real shell — an unrecognized piece is simply skipped.
- **`output_label`** returns a line built ONLY from <=5-digit integers off a known result
  pattern, for test/build/render labels; everything else is `""`.
- **`_step_label`** returns a fixed phrase, a base name from a fixed extension list, or a
  `command_label` — never anything else; nothing here depends on Hermes anymore.
- **What's left**: `redact()` (titles, status/progress lines) is still pattern-based, filtering
  sentences the agents themselves wrote — it is not claimed complete, same as round 3/4.

## Round 6: a PM row's own steps and status line, from its CURRENT turn

`pm_is_working` reads the gateway's own `session_turn_leases` (falling back to the last message's
shape, then the activity window); `pm_turn_activity` builds steps/status line from the latest
real `user` row onward, reading only assistant rows — a sentence `redact()` changes is dropped.


