# Link probe — how the Mac app reaches the team on the VPS (2026-12-25)

Run from the VPS, read-only. No config was changed, no plugin enabled, nothing restarted, no
sign-in attempted.

## Proven

- The VPS has one inbound door: the Hermes dashboard at its public HTTPS URL
  (`HERMES_DASHBOARD_PUBLIC_URL`, port 9119 inside). Ports 8642 (api server) and 8644 (webhook)
  listen on the box but are not routed from outside.
- That door is gated by Johnny's Nous sign-in and tells real routes from fake ones only after
  sign-in: without one, `/api/plugins/harness/runs`, a bogus plugin path and `/api/sessions` all
  answer 401; `/` redirects to `/auth/login?provider=nous`. So a 401 proves nothing about a route.
- `/api/status` is public and advertises `auth_flows: ["cookie", "native_pkce"]`,
  `auth_providers: ["drain-secret", "nous"]`, `auth_required: true`, version 1.1.0.
  `native_pkce` is the documented sign-in for native apps (RFC 8252): the app opens the system
  browser at `GET /auth/native/authorize` with a PKCE challenge and a `127.0.0.1:<port>` redirect,
  then `POST /auth/native/token` (code + verifier) returns `access_token`, `refresh_token`,
  `expires_at`; `POST /auth/native/refresh` rotates them; `POST /auth/native/logout` ends the
  login. REST calls carry `Authorization: Bearer`. All four routes exist in
  `hermes_cli/dashboard_auth/routes.py` on this box. Docs: hermesagent.com/docs/guides/desktop-native-signin.
- A dashboard plugin (`$HERMES_HOME/plugins/<name>/dashboard/plugin_api.py`, a FastAPI router)
  mounts at `/api/plugins/<name>/` behind the same gate. Several are enabled in `plugins.enabled` today: `harness`
  (read-only run map), `founder-os` (`/roster`, `/feed`, websocket `/events`), `org-console`
  (`/org`). The feed lane reuses or extends one of these where it fits; a new `huddle` plugin
  covers only what they do not return.
- The team data exists as files: `/opt/data/cache/delegation/live/<deleg>/manifest.json`
  (goal, status, model, started/completed, per-task log path) and `task-N.log` with
  `PROGRESS: NN% — <step>` lines; harness runs in `/opt/data/dev-team/harness/runs/`; swarm
  boards; `/opt/data/cache/progress` (thread-keyed task state); `sessions/sessions.json`
  (session key = platform, channel, thread); the registry maps channel to project.
- Questions and permission prompts are first-class in the gateway: each session keeps a table of
  open prompts (`gateway/session_pending_controls.py`), published as `clarify.request` /
  `approval.request` events and answered by the RPC methods `clarify.respond` /
  `approval.respond` (`prompt_id` + `execution_generation`). Hermes Desktop uses this wire over
  the dashboard's `/api/ws` socket.

## Not proven yet (first lanes settle these)

1. A real sign-in from Johnny's Mac through `/auth/native/*` (needs his browser; first run of the app).
2. That a prompt raised in a Slack-started session (how the team runs today) is visible to, and
   answerable by, a second client on `/api/ws`. The code path is platform-neutral by reading;
   it has not been exercised. Fallback: the answer is posted into the agent's Slack thread.
3. Whether a new user plugin mounts without a gateway restart (`web_server_plugin_remount.py`
   suggests yes). The gateway cannot be restarted from inside itself; if a restart is needed it
   is Johnny's click in the portal.
4. Permission prompts will be rare: `approvals.unattended_mode` is `approve` on this box, so the
   team is auto-approved today. The card is built and shown in demo data; it fires for real only
   if that setting changes.

## Sign-in facts (round-2 PM review item D, for the auth lane)

Read-only, from `hermes_cli/dashboard_auth/routes.py` (named in "Proven" above). Exact request/
reply shapes the auth lane's `PKCE`/`SessionController`/`TokenStore` must match:

- `GET /auth/native/authorize` needs query params `code_challenge`, `code_challenge_method=S256`,
  `redirect_uri` (http, an IP literal — `127.0.0.1`, never a hostname — and no fragment) and
  `state` (a CSRF token the app generates and must verify on the callback).
- The callback (the app's loopback listener) receives `code` and `state` as query params; the
  app must reject a callback whose `state` doesn't match the one it sent.
- `POST /auth/native/token` takes `code` + `code_verifier` (the PKCE pair). The reply has
  `access_token`, `refresh_token`, `expires_at`, `provider` and `user_id`, and sometimes
  `login_id` — `Core/Contract/StoredSession.swift` stores exactly these fields.
- `POST /auth/native/refresh` takes `refresh_token` + `provider`.
- `POST /auth/native/logout` takes `login_id`, `token`, `access_token`.
- `PKCE.authorizeURL` (`Core/Auth/PKCE.swift`) already builds the query string above, including
  `state`. `PKCE.challenge(for:)` still `throws` (`PKCEError.challengeNotImplemented`) — it must
  not silently return the verifier unchanged, which looked finished and was cryptographically
  wrong; the auth lane replaces it with a real SHA-256 (CryptoKit, Mac-only).

## Rules for whoever builds the link

- Never try to pass the gate without Johnny's sign-in (no cookie or token harvesting, no
  loopback tricks, no unauthenticated route). Plugin routes stay behind the gate.
- The feed is read-only and returns summaries, never raw logs wholesale: log tails are capped and
  pass through a secret redactor (logs can contain tokens).
- Enabling the plugin is `hermes config set plugins.enabled '[...existing..., "huddle"]'`
  (read the current list first; `config set` replaces the array). The PM does it, not a lane.
