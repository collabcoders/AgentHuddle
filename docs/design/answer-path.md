# Answer path — how an Allow/Deny/Send gets back to the gateway

Round 2 (PM review `scaffold-round2.md` item D): the frames below were rewritten to match the
real gateway contract (`/opt/hermes`, read-only — never import or call the running gateway).
The round-1 version of this document invented `allow`/`note`/`answers` fields that the gateway
would have refused; every shape here is cited to its source.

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
— exactly `approval/clarify_gateway.py::_coerce_multi_select_text`'s own encoding
(lines 217-234), e.g. `"[\"staging\", \"prod\"]"`. `AnswerFrames.encodeMultiSelect` builds this.

## Who builds what

- `Core/Answer/AnswerFrames.swift` (done, tested on Linux — `Agent HuddleTests/AnswerTests.swift`):
  pure `RequestAnswer` -> JSON-frame mapping, validating `session_id`/`execution_generation`
  first (`AnswerFrameError.missingSessionId`/`.missingExecutionGeneration` — never sent as `""`
  or `0`).
- `App/Answer/AnswerSocket.swift` (stub, builds and validates the real frame + allocates the
  JSON-RPC `id` today): the answer lane adds the real `URLSessionWebSocketTask` connection to
  `wss://<dashboard>/api/ws`, auth (Bearer token from `SessionController.validAccessToken()`),
  reconnect-with-backoff, and matching `{status, prompt_id}` replies back to the request that
  sent them by the `id` this file already assigns.
- `App/HuddleStore.swift`'s `respond(_:answer:)` sets a per-request `AnswerOutcome`
  (`Core/Store/AnswerOutcome.swift`): `.sending` while in flight, `.sent(label)` on success (the
  row keeps the label 2s, video frame 9's "Allowed ✓"), `.failed(message)` on error (the card and
  its picks stay so Johnny can retry — `respond` no longer swallows errors with `try?`). In demo
  mode (no `responder` injected) an answer succeeds locally.

## Unproven until the answer lane exercises it

1. Whether a prompt raised in a Slack-started session (the normal case today) is visible to, and
   answerable by, a second client on `/api/ws` — this is read-only proven (events are visible);
   writing an answer from a second client has not been tried.
2. Whether the gateway accepts `clarify.respond`/`approval.respond` with no originating prompt
   context besides the bare `prompt_id`/`session_id`/`execution_generation` triple, or needs
   something else specific to Hermes Desktop's own session.

Fallback (also unproven end-to-end, link-probe.md item 2): if the wire answer is rejected, post
the answer into the agent's Slack thread instead (`slack_url` on the `HuddleAgent`/`HuddleGroup`)
— "Type in Slack" / "In Slack" already exist in the UI as that same escape hatch.
