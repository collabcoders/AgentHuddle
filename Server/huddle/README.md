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
