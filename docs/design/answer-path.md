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
    "session_id": "<HuddleRequest.sessionId>",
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
    "session_id": "<HuddleRequest.sessionId>",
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

1. Connect `wss://<dashboard>/api/ws?token=<accessToken>`.
2. Send `session.resume {session_id: HuddleRequest.sessionId}` with its own JSON-RPC id, and wait
   for its reply (skipping the `gateway.ready` event and any other activity that arrives first —
   `AnswerFrames.isGatewayReady`/`matchedReply` — this socket may be the panel's only connection,
   but the gateway's own event stream is shared, so an unrelated session's event can still arrive
   on it).
3. Send the real `approval.respond`/`clarify.respond` frame (its own id), wait for its reply.
4. Close.

`AnswerFrames.sessionResume`/`isGatewayReady`/`matchedReply`/`receipt` are the pure pieces;
`AnswerSocket` drives them against an injected `AnswerTransport`/`AnswerConnection` seam (its own
`URLSessionWebSocketTask` implementation in production).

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
