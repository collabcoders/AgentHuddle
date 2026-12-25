# Answer path — how an Allow/Deny/Send gets back to the gateway

Scaffold status: unproven (`docs/design/link-probe.md` items 2 and 3). This document is the
shape the answer lane implements against; `Core/Answer/AnswerFrames.swift` already builds these
frames from a `RequestAnswer` (real code, real tests pending from the answer lane).

## Wire

The gateway keeps an open-prompt table per session (`gateway/session_pending_controls.py`) and
publishes `clarify.request` / `approval.request` events over the dashboard's `/api/ws` socket.
Hermes Desktop answers on the same socket with the RPC methods `clarify.respond` /
`approval.respond`. Agent Huddle does the same thing as a second client.

### `approval.respond` (a `.permission` `HuddleRequest`)

```json
{
  "jsonrpc": "2.0",
  "method": "approval.respond",
  "params": {
    "prompt_id": "<HuddleRequest.id>",
    "session_id": "<HuddleRequest.sessionId>",
    "execution_generation": "<HuddleRequest.executionGeneration>",
    "allow": true,
    "note": null
  }
}
```

`allow: false` + a non-null `note` is Deny with the optional explanation (D6).

### `clarify.respond` (a `.question` `HuddleRequest`)

```json
{
  "jsonrpc": "2.0",
  "method": "clarify.respond",
  "params": {
    "prompt_id": "<HuddleRequest.id>",
    "session_id": "<HuddleRequest.sessionId>",
    "execution_generation": "<HuddleRequest.executionGeneration>",
    "answers": { "<question id>": ["<picked option label or free text>", "..."] }
  }
}
```

## Who builds what

- `Core/Answer/AnswerFrames.swift` (done, tested on Linux by the scaffold's call sites — the
  answer lane adds its own `AnswerTests.swift` suite): pure `RequestAnswer` -> JSON-frame mapping.
- `App/Answer/AnswerSocket.swift` (stub): the answer lane adds the real
  `URLSessionWebSocketTask` connection to `wss://<dashboard>/api/ws`, auth (Bearer token from
  `TokenStore`), reconnect-with-backoff, and matching responses back to the request that sent
  them.
- `App/HuddleStore.swift` already calls into a `RequestResponder` for `allow`/`deny`/
  `sendAnswers` — the answer lane's `AnswerSocket` is the real implementation passed in at
  launch (currently `HuddleStore()`'s default `responder: nil`, a deliberate no-op until the
  lane wires it up).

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
