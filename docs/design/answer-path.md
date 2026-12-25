# Answer path — how an Allow/Deny/Send gets back to the gateway

Round 2 (PM review `scaffold-round2.md` item D): the frames below were rewritten to match the
real gateway contract (`/opt/hermes`, read-only — never import or call the running gateway).
The round-1 version of this document invented `allow`/`note`/`answers` fields that the gateway
would have refused; every shape here is cited to its source.

Round 3 (answer lane): settles the handshake brief item 1 asked for — authentication, the attach
step `approval.respond`/`clarify.respond` require, permissions, Slack-started sessions, and the
error replies — then builds `AnswerSocket` for real against it. Still entirely static analysis of
`/opt/hermes` (read-only); the gateway itself was never called. See "Unproven" below.

## Wire

The gateway keeps an open-prompt table per session (`gateway/session_pending_controls.py`) and
publishes `clarify.request` / `approval.request` events over the dashboard's `/api/ws` socket.
Hermes Desktop answers on the same socket with the RPC methods `clarify.respond` /
`approval.respond`. Agent Huddle does the same thing as a second client. Every JSON-RPC request
needs its own `id`; the reply is `{status: "resolved" | "already_resolved", prompt_id}`
(`PromptResponseResult`, `/opt/hermes/tui_gateway/contracts/canonical.py:498-500`).

### `approval.respond` (a `.permission` `HuddleRequest`)

Params = `CanonicalApprovalParams`
(`/opt/hermes/tui_gateway/contracts/canonical_sessions.py:397-402`, registered as
`approval.respond` at line 443):

```json
{
  "jsonrpc": "2.0",
  "id": 7,
  "method": "approval.respond",
  "params": {
    "session_id": "<the id THIS connection's own session.resume reply named, item 11 below>",
    "execution_generation": "<HuddleRequest.executionGeneration>",
    "prompt_id": "<HuddleRequest.id>",
    "choice": "once"
  }
}
```

`choice` must be one of the prompt's own `HuddleRequest.choices` — there is no `allow` boolean
and no free-text `note`. `"deny"` is always present in `choices`
(`gateway/session_pending_controls.py:54`), so Deny is simply picking that token; Allow is
`"once"` (or `"session"`/`"always"` when offered). A prompt that lists `jobs`
(`HuddleRequest.hasJobs`) also needs `include` (the 1-based job indices to keep,
`session_pending_controls.py:166-181`) on an allow — this app never builds `include`, so such a
card offers only Deny and "In Slack", never Allow.

### `clarify.respond` (a `.question` `HuddleRequest`)

Params = `ClarifyRespondParams` (`/opt/hermes/tui_gateway/contracts/canonical.py:491-495`):

```json
{
  "jsonrpc": "2.0",
  "id": 8,
  "method": "clarify.respond",
  "params": {
    "session_id": "<the id THIS connection's own session.resume reply named, item 11 below>",
    "execution_generation": "<HuddleRequest.executionGeneration>",
    "prompt_id": "<HuddleRequest.id>",
    "answer": "once"
  }
}
```

`answer` is ONE string — never a dictionary of question-id -> answers (a clarify prompt is
always a single question, `CanonicalPendingPrompt.question`/`multi_select`,
`canonical_sessions.py:139-140`; a multi-question `AskUserQuestion` call without `clarify_batch`
becomes several separate prompts, each with its own `prompt_id` —
`canonical_sessions.py:324-326`). An empty `answer` is the gateway's own documented skip
(`gateway/session_pending_controls.py:155-156`) — this app never sends that automatically.
Multi-select answers are a JSON-array-string of the picked labels, in pick order, de-duplicated
— exactly `approval/clarify_gateway.py::_coerce_multi_select_text`'s own encoding (lines
217-234), e.g. `"[\"staging\", \"prod\"]"`. `AnswerFrames.encodeMultiSelect` builds this.

## Authentication: a native client's own token, not a browser ticket

`POST /api/auth/ws-ticket` (`/opt/hermes/hermes_cli/dashboard_auth/routes.py:699-711`) mints a
30s single-use ticket for the WS upgrade — but its own docstring says why it exists: *"browsers
cannot set `Authorization` on the upgrade"* (`dashboard_auth/ws_tickets.py:1-12`). A native client
is not a browser: the WS-upgrade auth gate (`_ws_auth_reason`,
`/opt/hermes/hermes_cli/web_server_chat.py:206-377`) also accepts a plain `?token=<access_token>`
query credential, verified against the SAME session-provider path the native bearer REST leg uses
(`verify_bearer`, `web_server_chat.py:311-324`, `web_server_chat.py:206-230` doc comment: *"a user
session access token (`?token=`) ... e.g. a token-mode Remote desktop connection"*). So
`AnswerSocket` dials `wss://<dashboard host>/api/ws?token=<accessToken>` directly with the same
access token `SessionController.validAccessToken()` already hands `FeedClient` — no ticket round
trip, nothing additional to mint or expire.

## Handshake: `session.resume` before any answer

After the WS accepts, the gateway sends one unsolicited frame — `{method: "event", params: {type:
"gateway.ready", ...}}` (`/opt/hermes/tui_gateway/ws.py:1011-1014`) — then waits for requests.
Sending `approval.respond`/`clarify.respond` straight away is refused: `AuthorityConnection.respond`
checks `actor not in live.subscribers.values()` first and raises `permission_denied` with
`SUBSCRIPTION_REQUIRED` (`field: "subscription", detail: "resume required"`) when it is not
(`/opt/hermes/gateway/session_authority.py:1549-1557`, `/opt/hermes/gateway/session_contract.py:11`).
Becoming a subscriber is exactly what `session.resume` does (`AuthorityConnection.resume` calls
`self.authority.attach(...)`, `session_controls.py:910-1031`); its params are `CanonicalResumeParams`,
which accepts bare `{session_id}` (`/opt/hermes/tui_gateway/contracts/canonical_sessions.py:65-81`,
every other field optional). So the full handshake per answer is:

1. Connect `wss://<dashboard>/api/ws?token=<accessToken>` (the token itself percent-encoded —
   round-3 item 13 below).
2. Send `session.resume {session_id: HuddleRequest.sessionId}` with its own JSON-RPC id, and wait
   for its reply (skipping the `gateway.ready` event and any other activity that arrives first —
   `AnswerFrames.isGatewayReady`/`matchedReply` — this socket may be the panel's only connection,
   but the gateway's own event stream is shared, so an unrelated session's event can still arrive
   on it). The reply's own `session_id` field is kept — round-3 item 11, next section — it is NOT
   always the same string that was asked for.
3. Send the real `approval.respond`/`clarify.respond` frame (its own id) with `session_id` set to
   THAT RESOLVED id from step 2, never `HuddleRequest.sessionId` directly, and wait for its reply.
4. Close.

`AnswerFrames.sessionResume`/`isGatewayReady`/`matchedReply`/`receipt` are the pure pieces;
`AnswerFrames.approvalRespond`/`clarifyRespond`/`frame(for:answer:sessionId:rpcId:)` all take that
resolved `sessionId` as an explicit parameter, never reading `request.sessionId` themselves (so a
caller cannot forget to use the resolved one); `AnswerSocket` drives them against an injected
`AnswerTransport`/`AnswerConnection` seam (its own `URLSessionWebSocketTask` implementation in
production).

### Round-3 item 11: why the answer's own `session_id` must be the RESOLVED one

`session.resume`'s reply can name a DIFFERENT session id than the one asked for: a non-`local-`
session id takes `session_controls.py`'s `elif row:` branch (`:948-954`) when its row is a
messaging-lane compression continuation — *"a messaging compression continuation attaches to its
lineage root, the session its lane's turns stream to; the reply names that root"*
(`messaging_owner_ref`, `:954`) — and the subscription this connection ends up holding is filed
under THAT resolved id (`self.subscriptions[ref.session_id] = snapshot.subscription_id`, inside
`resume()`, same local `ref` the compression branch reassigned).

`approval.respond`/`clarify.respond` do **not** repeat that resolution. Every session-scoped
method (including `resume`, `detach`, `respond`) is dispatched through the SAME generic wrapper,
which builds a FRESH `SessionRef` straight from THAT call's own `session_id` param, every time:

```
ref = SessionRef(self.actor.profile_id, params.get('session_id', ''))
```

(`/opt/hermes/gateway/session_controls.py:521` — this line runs once per incoming RPC, before
`resume`'s own compression-resolution branch above even exists; `resume`'s reassignment of its
local `ref` variable, lines `:924-954`, never escapes that one call). `SessionAuthority.respond`
then does a literal dict-key lookup, never re-resolved:

```
live = self.sessions[ref.session_id]
```

(`/opt/hermes/gateway/session_authority.py:1549`). So if `AnswerSocket` sent `approval.respond`
with the ASKED `session_id` while the resume that attached it resolved to a DIFFERENT one, this
lookup would miss the live session this connection is actually subscribed under. Fix: `AnswerSocket
.handshake` returns the resolved id from the resume reply (falling back to the asked one only if a
reply is shaped so oddly it carries none — no real gateway reply is), and `attempt` rebuilds the
answer frame with it, post-handshake, rather than reusing one frame built upfront with the asked
id. `AnswerTests.swift`'s `testAnswerSendsTheResumeRepliesResolvedSessionIdNeverTheAskedOne`
proves the sent frame carries the resolved id, not the asked one, when they differ.

## Permission: `session:respond` / `session:approve`, and does a second client get it?

`AuthorityConnection.__init__` grants `{session:read, session:submit, session:control,
session:approve, session:respond}` to ANY identity with a `user_id` and a matching
`instance_id`, unless the identity dict itself carries an explicit (narrower) `capabilities` key
(`/opt/hermes/gateway/session_controls.py:266-281`). A `?token=` connection's identity comes from
`_stamp_identity({user_id, provider, [issuer]})` (`web_server_chat.py:284-293`) — no
`capabilities` key — so **yes, a second client (Agent Huddle, alongside Hermes Desktop or the
web dashboard on the same session) gets both capabilities by default**, the same as the first.
`respond()` then checks the specific one for the prompt kind: `session:approve` for
`approval.respond`, `session:respond` for `clarify.respond`
(`session_authority.py:1549-1552`) — both present by default, so neither card is silently
unreachable because of capability alone; only the subscription check (above) gates it.

## Slack-started sessions

Nothing in `resume()`/`respond()` branches on `live.source.platform` (LOCAL vs. a messaging lane)
for either the attach or the answer itself — `_resume_local_info` only changes what extra info the
reply carries (`session_controls.py:889-909`), never whether the attach or the answer is allowed.
So a prompt raised in a session Slack started is, on paper, answerable the same way: `session.resume`
with that `session_id` attaches this connection as a subscriber, then `approval.respond`/
`clarify.respond` goes through exactly as for a local session. Once answered, the gateway publishes
`{kind}.settled` on the session's event stream for every other viewer
(`gateway/session_pending_controls.py:147-149`) — the mechanism a Slack-side bot relay would use to
stop offering its own buttons, though reading that side (Slack's view) is outside `/opt/hermes` and
outside this lane's read-only sources, so it is asserted here, not traced end to end.

## Error replies

- **Stale generation**: `AuthorityRefusal('stale_generation')` — wire `{error: {code: 4001,
  message: "stale_generation"}}` (`session_authority.py:1558-1559`, `session_controls.py:581-586`
  for the generic refusal-to-wire mapping).
- **Unknown prompt**: NOT an error. `PendingControls.respond` returns `{status:
  "already_resolved", prompt_id}` as an ordinary JSON-RPC `result` when `prompt_id` is no longer
  in its pending table (`gateway/session_pending_controls.py:128-130`) — already `AnswerReceipt
  .alreadyResolved` in this app's contract (`Core/Contract/Protocols.swift`).
- **Choice not offered**: `AuthorityRefusal('invalid_params')` when the submitted `choice`/`answer`
  is not one of the prompt's own `choices`, or the response shape doesn't match exactly
  (`gateway/session_pending_controls.py:139-160`) — wire `{error: {code: 4001, message:
  "invalid_params"}}`.
- **No permission**: `AuthorityRefusal('permission_denied', field: "subscription", detail: "resume
  required")` when not yet subscribed (above), or a bare `permission_denied` from
  `authority.authorize` when the capability itself is missing (narrowed identity) —
  `session_authority.py:1553`. Both surface as `{error: {code: 4001, message:
  "permission_denied"}}`; this app never echoes the raw `field`/`detail` to Johnny, only a plain
  sentence (`AnswerSocketError.errorDescription`).

Every refusal's wire `message` is exactly `AuthorityRefusal.reason` — the same string value in
every case above — so `AnswerFrames.matchedReply`'s `.error(reason:)` needs no separate parsing
per refusal kind; `AnswerSocket` maps the handful of reasons it recognises to a plain sentence and
falls back to a generic one for anything else (`AnswerSocketError.sentence(forRefusalReason:)`).

## Who builds what

- `Core/Answer/AnswerFrames.swift` (tested, `Agent HuddleTests/AnswerTests.swift`): pure
  `RequestAnswer` -> JSON-frame mapping (`approvalRespond`/`clarifyRespond`/`frame`,
  validating `session_id`/`execution_generation` first — `AnswerFrameError`, never sent as `""`
  or `0`), the handshake frame (`sessionResume`), and reply parsing (`isGatewayReady`,
  `matchedReply` by JSON-RPC `id`, `receipt(from:)`).
- `App/Answer/AnswerSocket.swift` (tested, Mac-only like `SnapshotRunnerTests` — it is an
  App-layer type, not part of the Linux-compiled `HuddleCore` package): a real
  `URLSessionWebSocketTask` behind an injected `AnswerTransport`/`AnswerConnection` seam. Connects
  on demand, authenticates with the caller's own bearer token (above), sends `session.resume`,
  waits for its reply, sends the one real answer frame, waits for ITS reply (10s), closes. Never
  retries once the answer frame itself was sent — the reply may simply never have arrived, and a
  retry could double-answer a prompt the first attempt actually resolved — `AnswerSocketError
  .afterSend`'s message points Johnny at Slack instead. A failure before that point (connect,
  auth, the `session.resume` round trip, including an explicit refusal of it) may retry once.
  `init()` (no args) is kept compiling for existing call sites until lane `core` wires the real
  `init(baseURL:tokenProvider:)` (swarm contract 2026-12-25 14:48:14) into `AgentHuddleApp.swift`
  after the merge; it behaves like the old stub (builds/validates the real frame, never sends it).
- `App/HuddleStore.swift`'s `respond(_:answer:)` sets a per-request `AnswerOutcome`
  (`Core/Store/AnswerOutcome.swift`): `.sending` while in flight, `.sent(label)` on success (the
  row keeps the label 2s, video frame 9's "Allowed ✓"), `.failed(message)` on error (the card and
  its picks stay so Johnny can retry — `respond` no longer swallows errors with `try?`). In demo
  mode (no `responder` injected) an answer succeeds locally.

### Found, outside this lane's footprint

`HuddleStore.respond`'s catch sets `.failed(message: String(describing: error))`
(`App/HuddleStore.swift:287`) rather than `error.localizedDescription` — `String(describing:)` on
an error enum prints its Swift case name (e.g. `afterSend`), not `LocalizedError.errorDescription`.
Every `AnswerSocketError` in this file carries a careful plain-English sentence specifically so
Johnny never sees a case name (AGENTS.md: "Errors the user sees are plain sentences, never a Swift
enum name") — but as written, `HuddleStore` (PM-owned, outside this lane's footprint) never reads
it. One-line fix for whoever owns that file: `String(describing: error)` -> `error
.localizedDescription`. Flagged on the swarm board and here rather than edited directly.

## Unproven until the answer lane's read of the real gateway is exercised

Nothing in this round called the running gateway (forbidden by the brief); everything above is
read from `/opt/hermes` source, not observed on the wire. Specifically unproven:

1. Whether a prompt raised in a Slack-started session is visible to, and answerable by, a second
   client on `/api/ws` the way this document reasons it should be — read-only proven (events are
   visible, and the permission/attach code paths do not special-case Slack), not exercised.
2. Whether the gateway accepts `approval.respond`/`clarify.respond` immediately after this app's
   own `session.resume` on a FRESH connection with no prior history/transcript read (`omit_messages`
   is not set here, so a resume also returns the full transcript — bandwidth this app discards,
   never a behavioural concern, but untested against a real gateway).
3. Whether the access-token-as-`?token=` path (rather than a minted ws-ticket) is in fact enabled
   on Johnny's gateway configuration (gated vs. loopback mode changes which credentials
   `_ws_auth_reason` even reaches — `web_server_chat.py:247-254`); if it turns out disabled, the
   fallback is minting a ws-ticket via `POST /api/auth/ws-ticket` with the same bearer token
   first, which this design already positions `AnswerSocket`'s `openConnection` step to add
   without changing anything else.

Fallback (also unproven end-to-end, link-probe.md item 2): if the wire answer is rejected, post
the answer into the agent's Slack thread instead (`slack_url` on the `HuddleAgent`/`HuddleGroup`)
— "Type in Slack" / "In Slack" already exist in the UI as that same escape hatch.

## PromptWatcher: the one socket that reads open prompts

Lane `prompts` item 1-2: a SEPARATE, long-lived `/api/ws` connection from `AnswerSocket`'s
(its own `PromptConnection`/`PromptTransport` seam, `App/Answer/PromptWatcher.swift`) — one
socket for every Slack PM session the feed names (`HuddleAgent.sessionId`), never the gateway
itself, read-only static analysis as above.

### What `session.resume` (the attach) actually does — `/opt/hermes/gateway/session_controls.py:911`

Traced end to end for `{session_id, omit_messages: true}`, the only params `PromptWatcher` ever
sends:

1. **Compression resolution** (`session_controls.py:911-954`): a plain, non-`local-`-prefixed
   session id (every Slack PM session) takes the `elif row:` branch (`:948-954`) — *"a messaging
   compression continuation attaches to its lineage root, the session its lane's turns stream to;
   the reply names that root"* (`messaging_owner_ref`, `:954`). This is the "may name another
   session id than asked" the brief warns about; nothing here is specific to this app, it is the
   same resolution ANY client's `session.resume` gets.
2. **Capability check only** (`:968` reads `.source`, `:977-979`
   `if 'session:control' in self.actor.capabilities and ... Platform.LOCAL`): a LOCAL session's
   launch policy is re-read on attach (`refresh_resumed_policy`) — gated to `Platform.LOCAL`,
   so it NEVER fires for a Slack-started session, which is all this watcher ever attaches to
   (swarm decision 2026-12-25 15:23:26: "attach only to Slack sessions"). No mutation of any kind
   for the sessions this app watches.
3. **`omit_messages: true` -> `history=False`** (`:982`, `:990`:
   `self.authority.attach(self.actor, ref, history=not omit, ...)`) — skips the transcript/lineage
   read entirely (`session_authority.py:452-490`'s `prepare_history` call is skipped when
   `history` is false): this is the fix brief item 5/1 asked for, confirmed at its exact call site.
4. **`SessionAuthority.attach`** (`session_authority.py:452`): re-checks `session:read`
   (`authorize`, `:457`/`:470`/`:479` — read-only capability, already granted to any identity
   with a matching `user_id`+`instance_id`, same as `AnswerSocket`'s own grant, above), joins this
   connection as a subscriber (`_join_viewer`, `:482`), cancels any pending close for the session
   now that a viewer is back (`cancel_persisted_close`, `:487`), and calls
   `reask_on_attach` (`:488-489` -> `gateway/session_deferred_pick.py:42-50`): a no-op UNLESS a
   *different, pre-existing* guarded destructive pick is stuck `awaiting_confirm` — then it
   re-presents that ALREADY-PENDING pick to the newly attached viewer too, it does not create one.
   Nothing here submits input, interrupts a turn, or steers anything.
5. **Reply fields `resume()` returns** (`session_controls.py:1019` dict literal): `session_id`
   (the possibly-resolved id from step 1), `subscription_id` — the exact key this connection's
   later `session.detach` must use (`:1042`, below) — and `prompts: list(snapshot.prompts)`
   (`:1024`, the open-prompt dicts `PromptRules.resumeOutcome`/`request(from:...)` decode).
6. A background, off-path task (`_spawn_notice`, `session_controls.py:956-963`): a low-disk
   auto-prune NOTICE, unrelated to any prompt or turn state; fired on every attach from every
   client, not specific to this app.

Net: attaching reads open prompts and the resolved session id/subscription id, re-checks two
already-granted read capabilities, and (only for a LOCAL session, which this watcher never is)
refreshes a cached policy — no submit, interrupt, steer, control or device hello, matching brief
item 2.

### Events on the same socket, after attach

The gateway's event frame shape is the SAME for every event type (`session_events.py:162-189`,
`SessionEvents.publish`): `{jsonrpc: "2.0", method: "event", params: {..., type: <event_type>,
session_id: <LIVE/resolved id>, payload: <the prompt dict>, replay_epoch, seq}}`. `PromptWatcher`
acts only on `approval.request`/`clarify.request` (open) and `approval.settled`/`clarify.settled`
(answered, whether by this app, Hermes Desktop, or Slack itself — `gateway
/session_pending_controls.py:147-149` publishes `.settled` for every viewer once ANY of them
answers); `params.session_id` is always the LIVE/resolved id, so `PromptWatcher` reverses the
`attachments` map it built from each session's own resume reply to find which ASKED session id
the event belongs to (`PromptWatcher.askedSessionId(forLive:)`).

### `session.detach` — giving a dropped session back

`session_controls.py:1042`: `set(params) - {'end_reason', 'reset_to_session_id'} !=
{'session_id', 'subscription_id'}` is `invalid_params` — detach needs EXACTLY the `session_id` +
`subscription_id` pair the matching resume's reply handed back (not the asked id, when they
differ), which is exactly what `PromptWatcher`'s `attachments` entry (`PromptRules.ResumeOutcome`)
was kept for. Omitting `end_reason` (the only thing this app ever sends,
`AnswerFrames.sessionDetach`) keeps it "a viewer leaving"
(`session_authority.py:544-575`'s `detach`, the `if end_reason:` branch at `:561-564` is what
would instead close the session for every other viewer, including Slack's own relay) — never
taken here.

### Round-3 review (`r3-prompts.md`): timing and recovery fixes

The PM's round-2 review (CI `cf44097`) confirmed the wire shapes above but found the first
`PromptWatcher` design unsound under timing and recovery. The fixes, in the same order as the
brief:

- **Items 1-2 (a prompt can be missed for good / a reply racing ahead of its own listener)**:
  the OLD design answered a `session.resume` reply through a `CheckedContinuation` registered
  only AFTER `send` was awaited, read by a SEPARATE `Task` from a shared reader loop — a reply (or
  an unrelated event for the same session) arriving in the gap before that registration, or before
  the awaiting `Task` resumed execution, was silently lost. Fixed by applying a resume's reply
  SYNCHRONOUSLY, inside the one read loop that received it (`handle(frame:)` ->
  `handleResumeReply`), matched by a plain `[rpcId: askedId]` dictionary populated BEFORE `send` is
  even awaited — there is no continuation, no second `Task`, no gap. An event for a live id this
  watcher doesn't recognise YET (the matching attach is still in flight) is buffered
  (`bufferedEventsByLiveId`, bounded to while at least one attach is pending) and replayed, in
  order, right after that session's snapshot applies — a settle replayed after the snapshot still
  wins (`PromptWatcherTests.testASettleBufferedDuringAttachWinsOverTheSnapshotThatAlsoListsIt`).
- **Item 3 (a failed attach is never retried)**: `unattachedRetryDelaySeconds`/
  `unattachedNotBefore`, per asked session id, 30s doubling to a 5 minute cap, reset the moment
  that id next attaches; `watch(sessionIds:)` retries every still-watched, not-yet-attached,
  not-already-in-flight id on every call it gets (driven by `wire`'s own per-feed-poll calls — no
  separate internal timer) — `attemptResumeIfEligible`'s own guard means never two attaches in
  flight for the same id.
- **Item 4 (refusals are silent)**: `onProblem` now also covers "Can't read requests for N
  agent(s). Answer those in Slack." whenever at least one watched session has no working attach
  while the socket itself is up (D12: nothing silent); only fires when the message actually
  changes.
- **Item 5 (two sockets)**: an `isConnecting` flag — `watch` only calls `connect()` when there is
  no connection, no connect already in flight, and no reconnect pause already running; it never
  shortens a pause that is already counting down.
- **Item 6 (backoff never grows)**: `URLSessionWebSocketTask.resume()` returns before the real
  handshake with the server completes, so a `connect()` that "succeeds" against a peer that then
  refuses everything used to reset the backoff and clear `onProblem` against nothing. Fixed:
  both resets now happen only on the read loop's FIRST ACTUALLY RECEIVED frame.
- **Item 7 (every short drop looks like new requests)**: a dropped connection no longer clears
  `promptsByAskedSessionId` — the last known prompts are kept (so `onChange` never empties and
  refills, which would make `wire` treat them as brand new, replaying the sound and re-opening the
  panel) until a FRESH per-session snapshot replaces them on re-attach. A re-attach that is refused
  drops that one session's prompts (no longer trustworthy).
- **Item 8 (a dead socket is not noticed)**: `PromptConnection.ping()` is a native WebSocket
  protocol ping (`URLSessionWebSocketTask.sendPing`), sent every 25s — NEVER the JSON-RPC
  `gateway.ping`, which marks a client active for the gateway's scale-to-zero check
  (`tui_gateway/ws.py:30-48`) and would be exactly the wrong signal to send just to notice a dead
  peer. No pong within 10s counts as a drop; the timeout path closes the connection FIRST, same
  reasoning as `AnswerSocket.awaitReply`'s equivalent fix.
- **Item 9**: `handleDisconnect` now closes the dying connection every time (it previously didn't).
  `receive()` throws a dedicated `PromptFrameDecodeFailed` for exactly one undecodable frame; the
  read loop skips just that one frame and keeps reading — only any OTHER thrown error ends the
  connection.
- **Item 10 (`session.replay_gap`)**: this event means the gateway ended this subscription outright
  (`session_events.py`'s `SessionEvents.publish` -> `self.fanout.write(frame, overflow=...)`: a
  peer whose event subscription fell behind the ring buffer gets this instead of the frame it
  missed). `PromptWatcher` re-attaches that one session immediately, bypassing the normal backoff
  — a renewal, not a failure.
- **Item 13 (`+` in the token query)**: `URLComponents.queryItems` leaves a literal `+` alone (it
  is a legal, unescaped query character per RFC 3986), but the server's query parsing treats `+`
  as a space (the common form-urlencoded convention) — silently truncating/corrupting a base64
  token that happens to contain one. Both sockets now build `percentEncodedQuery` themselves with
  `+` excluded from the allowed set, bypassing `URLComponents`'s own encoder.

A dropped socket still reconnects with a growing pause (2s, 4s, 8s, 16s, 32s, capped at 60s,
subject to item 6's reset rule above), re-attaching to everything still in `watchedSessionIds`.
`onProblem` (D12: one plain sentence, never a raw error or token) special-cases
`SessionControllerError.notSignedIn` the same way `AnswerSocketError` does; every other
connect/read failure, and every stranded-session case (item 4), gets its own fixed sentence, never
`error.localizedDescription`.

### Round-3 item 12: expired prompts

Nothing proactively tells an ALREADY-ATTACHED, long-lived viewer like this one that a prompt
crossed its own `deadline_at`. The only place that ever reconciles a prompt no longer actually
pending and publishes `{kind}.settled` for it is `PendingControls.snapshot`
(`/opt/hermes/gateway/session_pending_controls.py:112-123`) — and its own "no longer active" check
is NOT time-based at all: `not route.event.is_set()` for a clarify, or no longer present in
`list_gateway_approvals(route)` for an approval (`:113-117`). `snapshot` only ever RUNS as a side
effect of `session.resume` (the attach path builds `prompts` from
`live.controls.snapshot(ref.session_id, active_generation)`, `session_authority.py:528`) or of
`respond` (`gateway/session_pending_controls.py:124`, `self.snapshot(session_id, generation)` as
its first line) — i.e. only when SOME client resumes or answers. A socket that attached once and
just keeps listening, the way this watcher does, is never separately told "that one timed out":
`deadline_at` itself is read lazily, only when answering — `session_prompt_ledger.py:119-120`'s
`_late(found, now)` feeds `_raise_refusal`'s `EXPIRED` branch
(`session_prompt_ledger.py:142-146`: `raise AuthorityRefusal('stale_generation',
field='deadline_at', ...)`), which refuses a late ANSWER; it does not settle the prompt or notify
any other viewer on its own.

Fix: `PromptWatcher` tracks `deadline_at` itself (`deadlines: [promptId: Double]`, read via
`PromptRules.deadline(from:)`/`ResumeOutcome.deadlines` — `HuddleRequest` itself is frozen, no
room for the field there) and removes a card locally the moment its own clock passes that
deadline (`expireOverdue(now:)`, swept every 5s in production; left internal, not `private`, so
`PromptWatcherTests` can drive it with a controlled `now:` instead of a real sleep). A prompt with
no `deadline_at` (the common case — `_stamps` only stamps one for a prompt with a viewer timeout)
is never touched by this sweep.

### Round-4 review (`r4-prompts.md`): six remaining `PromptWatcher` bugs

The round-3 review accepted `AnswerSocket` and items 1-13 above; everything left was inside
`PromptWatcher` itself:

- **Item 1 (every drop handled twice)**: `generation` was documented as raised on every
  reconnect, but only `stop()` ever did it. `handleDisconnect` cancelled the ping task, but a
  `try? await Task.sleep` silently swallows `CancellationError` — the task woke up anyway, its OWN
  generation check still passed (nothing had bumped it), it pinged the now-dead connection, that
  failed too, and `handleDisconnect` ran a SECOND time for the exact same drop: the backoff doubled
  twice and a second, uncancelled reconnect timer replaced the first. Fixed: `generation += 1` is
  now the very FIRST thing `handleDisconnect` does, before anything else is cancelled or
  scheduled — every other in-flight task's generation check (ping loop, reconnect timer, resume
  timeout) now correctly recognises it no longer speaks for the current connection. Every
  `try? await Task.sleep` site also re-checks `Task.isCancelled` on waking (not just the generation
  number), and `scheduleReconnect` cancels any existing `reconnectTask` before creating a new one.
- **Item 2 (a failed send is not a refusal)**: a SEND failure for `session.resume` (the frame never
  reached the server — the socket itself is broken) used to call the same function as an actual
  refusal reply, dropping the session's prompts and blocking a retry for 30s even on a brand-new,
  healthy connection. Fixed: a send failure now calls `handleDisconnect(error:)` (treated exactly
  like any other dropped connection); `markAttachFailed` split into `markAttachRefused` (a real
  error reply — drops the prompts, round-3 item 7) and `markAttachTimedOut` (no reply at all —
  keeps them, only sets the retry pause).
- **Item 3 (false problem line)**: `watch` called `recomputeProblem()` BEFORE its own attach-attempt
  loop, and the stranded-count formula ("watched minus attached minus pending") counted a
  brand-new id as stranded for the brief instant between being added to `watchedSessionIds` and
  getting its OWN `attemptResumeIfEligible` call — flashing "Can't read requests for 1 agent" for
  every new agent. Fixed: the formula now reads `watchedSessionIds.intersection(unattachedNotBefore
  .keys)` — only ids with an ACTUAL recorded failure (set exclusively by `markAttachRefused`/
  `markAttachTimedOut`) — and `recomputeProblem()` is called after the attach-attempt loop, not
  before.
- **Item 4 (expiry stops while offline)**: the deadline sweep (`expireOverdue`) was started in
  `connect()` and cancelled in `handleDisconnect`, so a request that crossed its `deadline_at`
  during a long drop kept its Allow button until the NEXT successful reconnect. Fixed:
  `startExpirySweepLoopIfNeeded` now starts once from the first `watch()` call and is cancelled
  only by `stop()` — entirely independent of the connection; `connect()`'s success path also calls
  `expireOverdue(now:)` once immediately, so a prompt that already expired while offline (and is
  kept, round-3 item 7) disappears the moment the socket is back, not up to
  `expirySweepIntervalSeconds` later.
- **Item 5 (subscription left behind)**: if an id left the watched set while its OWN
  `session.resume` was still in flight, the eventual reply was silently discarded — the gateway
  kept thinking this connection was subscribed to it. Fixed: `handleResumeReply`'s success path
  now checks whether the id is still watched; if not, it sends the plain `session.detach` for the
  subscription that reply just granted (`AnswerFrames.sessionDetach`, still never an `end_reason`)
  instead of dropping it on the floor.
- **Item 6 (`sendPing` double-invoke)**: `URLSessionWebSocketTask.sendPing`'s completion handler can
  fire MORE than once when the socket dies mid-ping (an Apple API quirk) — a second `resume` of a
  `CheckedContinuation` is a fatal error. Fixed: `firstCallOnlyContinuation<T>` wraps any
  completion-handler API with a lock-guarded "only the first call counts" gate;
  `URLSessionPromptConnection.ping()` goes through it instead of a bare
  `withCheckedThrowingContinuation`.

### Who builds what (prompts lane)

- `Core/Answer/PromptRules.swift` (tested, `PromptTests.swift`): pure prompt-dict ->
  `HuddleRequest` decoding (`request(from:sessionId:receivedAt:)`), the real `merging(_:prompts:)`,
  and `resumeOutcome(result:askedSessionId:receivedAt:)` for `PromptWatcher`'s own bookkeeping.
- `App/Answer/PromptWatcher.swift` (tested, Mac-only like `AnswerSocketTests` — App-layer, not
  part of the Linux-compiled `HuddleCore` package): the one socket described above, behind an
  injected `PromptConnection`/`PromptTransport` seam (its own `URLSessionWebSocketTask`
  implementation, `maximumMessageSize` raised to 16 MB in production, same reasoning as
  `AnswerSocket`'s).

### Unproven (same caveat as the rest of this document)

Everything above is read from `/opt/hermes` source with exact file:line citations, never
exercised against a running gateway (forbidden by the brief). Specifically: whether a Slack PM
session's `session_id` as the feed reports it is, in practice, ALWAYS already the lineage root (so
the compression-resolution branch in step 1 above rarely or never actually fires for this app's
traffic) is asserted from the code path, not observed on the wire.
