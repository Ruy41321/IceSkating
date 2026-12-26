# 6. Backend (`IceSkatingDedicatedServer` repository)

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.
>
> Sections left out of this chapter: Services; Privacy policy and EULA; Tests.

## Endpoint discovery (service registry)

Clients get the backend base URL from the ServiceRegistry (`https://registry.luigipennisi.dev`, a separate
project). Autoload
`ServiceRegistry` (`global_script/service_registry.gd`):

- Lookup: `GET /v1/services/ice-skating-api?environment=production` (5 s timeout). The record's
  `baseUrl` is `https://iceskating.luigipennisi.dev/api/v1/`; it always ends with `/` and the
  `GameAPI` paths are relative (`effective_api_base_url + "auth/login"`).
- The answer is signed (ECDSA P-256 / SHA-256, DER signature over the decoded `payload` bytes). The
  public key (keyId `99de1a87d38ec7f2`) is embedded in `service_registry.gd` (`PUBLIC_KEY`): never
  fetch it at runtime. If the registry signing key is rotated, update the constant and ship a build.
  `payload.key`/`environment` must match the request and `baseUrl` must be `http(s)://…/`.
- The last verified URL is cached in memory and in `user://settings.cfg` (`[service_registry]
  api_base_url`) and reused for 30 s. Network error, timeout, `429`, `5xx`, `404` or invalid signature
  → keep the cached URL and retry after 30 s, doubling up to 5 min (`429` honours `Retry-After`).
  No cached URL → `""`: API calls fail with the usual network error ("backend unavailable").
- `GameAPI` resolves at startup (before restoring the saved session), before every login
  (`check_api_status`), and again after any request fails with a network error.
- The WebSocket URL is derived from the same host: `wss://<host>/ws`.
- The dedicated server (`--server`) does not use the registry: it uses `API_SERVER_URL` (a trailing `/`
  is added if missing).


## Database schema (`api/migrations/0001_initial_schema.sql`)

```
users                                   user_tokens (email links)          refresh_tokens
─────                                   ─────────────────────────          ──────────────
id                int identity PK       id          PK                     id          PK
username          ^[A-Za-z0-9_]{3,20}$  user_id     FK users (CASCADE)     user_id     FK users (CASCADE)
                  UNIQUE lower()        purpose     verify_email |         family_id   uuid (one per login)
email             lowercase, UNIQUE                 password_reset         token_hash  SHA-256, UNIQUE
password_hash     Argon2id (PHC)        token_hash  SHA-256, UNIQUE        expires_at, revoked_at
email_verified_at nullable              expires_at, used_at
created_at, last_login_at
map_completed     int ≥ 0               maps                               user_completed_maps
best_score        int ≥ 0               ────                               ───────────────────
terms_version, terms_accepted_at (0003) id int identity PK                 (user_id, map_id) PK
skin              nullable (0004)       map_name UNIQUE (3–100)            completed_at
                                        difficulty 1..5
                                        completed_times, played_times
```

Rank = `1 + number of users with a higher score` (same as SQL `RANK()`), in both leaderboards: the same score
gives the same position. `skin` is the character the player wears, shown in the leaderboards; the API accepts only
the names in `SKINS` (`game.js`): add a new character there and deploy before releasing the game that has it (until
then the others see the previous one; a game that does not know a character shows the default one). Leaderboards are
computed by query (no view). An hourly job deletes expired links and sessions and accounts never
verified after `UNVERIFIED_ACCOUNT_TTL_DAYS` (7), freeing their username and address.

Schema changes: add `migrations/NNNN_description.sql`; never edit an applied file.


## Accounts and security rules

Mirrors the design of the Game Launcher backend.

| Topic | Rule |
|---|---|
| Passwords | Sent as typed over HTTPS and hashed by the server with **Argon2id** (19 MiB, 2 passes: OWASP minimum, sized for the small shared VPS). Length-only policy 8–128. The old client-side SHA-256 with a static salt was dropped: it became the password itself and added nothing once TLS is in place |
| Access token | JWT HS256, 15 min (`ACCESS_TOKEN_TTL_SECONDS`), `iss`/`aud` checked, algorithm pinned. Sent by the client to the game server when connecting |
| Refresh token | 256 random bits, 30 days, only SHA-256 stored, rotated at every use. Presenting an already rotated token revokes the whole family (login session). Logout revokes the family |
| Email links | Single-use, only SHA-256 stored; verification 24 h, reset 60 min; a new link invalidates the previous unused one of the same kind. Base URL from `PUBLIC_BASE_URL`, never from the `Host` header |
| Link pages | `GET /verify-email?token=` and `GET /password-reset?token=` (`Cache-Control: no-store`, strict CSP, Italian/English via `lang`) **do not consume the token**: mail scanners open every link; a button POSTs to the API |
| EULA and privacy policy | No account becomes active without "at least 14 years old, EULA accepted, privacy policy read". The game sends `acceptTerms: true` at registration; `users.terms_version` and `terms_accepted_at` (migration 0003) store the version of the published texts (`TERMS_VERSION` in `auth.js`) and the time. **Older games** do not send the field: the account is created as before, but the page of the emailed link shows the checkbox and does not confirm the email without it (a password reset, which also confirms the email, asks for it too). Accounts already active before the migration keep NULL and are not asked |
| Login | Username or email. Unknown account and wrong password give the same 401 and cost the same (a dummy Argon2 hash). Correct password but email not confirmed → 403 `email_not_verified` |
| Enumeration | Reset request and resend always answer 202 with the same text and do not await the mail (no timing difference). Registration is the deliberate exception: 409 `username_taken` / `email_taken` |
| Failed mail at registration | The account stays; the answer says `verificationEmailSent: false`; resend is the way back |
| Password reset | Changes the hash, also confirms the email (the link proves ownership), revokes every session and other reset links |
| Rate limits (per client IP, behind Caddy via trusted `X-Forwarded-For`) | 300 requests / 15 min overall; login 10 **failed** / 15 min; register 5 / hour; token redemption, refresh and reset 20 / 15 min; mail-sending routes 3 / 15 min. Plus at most 3 mails / 15 min **per recipient** (in memory) |
| Internal routes | Only on the internal listener (port 3001, never published) and only with `X-Internal-Token` = `INTERNAL_API_SECRET` (constant-time comparison) |

Error bodies: `{"error": "<English message>", "code": "<code>", ["field": "<name>"]}`. The client
maps `code` to a localized message (`error_<code>` in `LocalizationManager`).


## Public API (`/api/v1/` on the public listener)

| Method | Endpoint | Body | Answer |
|---|---|---|---|
| GET | `health` | — | `{status: "ok"}` (503 if the DB is down) |
| POST | `auth/register` | `{username, email, password, lang?, acceptTerms: true}` (missing only from older games) | 201 `{verificationEmailSent, user{id, username, email}}`; 403 `terms_required` if `acceptTerms` is anything but `true`; 409 `username_taken`/`email_taken`; 400 `invalid_request` + `field` |
| POST | `auth/login` | `{login, password}` (username or email) | session; 401 `invalid_credentials`; 403 `email_not_verified` |
| POST | `auth/refresh` | `{refreshToken}` | new session; 401 `invalid_token` |
| POST | `auth/logout` | `{refreshToken}` | 204 always |
| POST | `auth/verify-email` | `{token, acceptTerms?}` | 200; 400 `invalid_or_expired_token`; 403 `terms_required` when they were not accepted at registration (the link stays valid) |
| POST | `auth/verify-email/resend` | `{login, lang?}` | 202 always |
| POST | `auth/password-reset/request` | `{login, lang?}` | 202 always |
| POST | `auth/password-reset/confirm` | `{token, newPassword, acceptTerms?}` | 200; 400 `invalid_or_expired_token`; 403 `terms_required` as above, only for an email never confirmed |
| GET | `auth/verify` | Bearer access token | `{valid: true, user{id, username, email, bestScore, mapsCompleted, rank, skin}}`; 401 |
| POST | `auth/delete-account` | Bearer access token + `{password}` | 204: the user row is deleted, its completions, refresh tokens (every session) and email links go with it (`ON DELETE CASCADE`), and a leftover access token fails `auth/verify` at once; 401 `invalid_token`/`invalid_credentials` (wrong passwords count towards the failed-login limit) |
| POST | `users/me/skin` | Bearer access token + `{skin}` | 204; 400 `invalid_request` for an unknown character; 401 |
| GET | `leaderboard?limit&offset` | Bearer access token, optional | Ranked: `{leaderboard: [{position, username, skin, best_score}]}` (`best_score > 0`, max 100; `skin` null if never sent). With a valid token also `me: {position, score, next: {username, score}}`: the caller's place (`position` null without a score) and the closest player with a higher score (`next` null for the first) |
| GET | `leaderboard/levels?limit&offset` | the same | Career: the same with `map_completed` |

Session = `{accessToken, refreshToken, tokenType: "Bearer", expiresIn, user{...}}`.


## Internal API (`/api/v1/` on port 3001, `X-Internal-Token` required except `health`)

| Method | Endpoint | Body / query | Description |
|---|---|---|---|
| GET | `auth/verify` | Bearer access token | The game server authenticates peers with the client's access token |
| GET | `maps/uncompleted` | `difficulty, user_id1, user_id2[, target_moves]` | `{mapId, mapName, grid}` of a map completed by neither user: one of the 5 closest to `target_moves`, any without it; 404 if none |
| GET | `maps/reserve` | | `{reserve: [n1..n5]}`: maps nobody has completed, per difficulty |
| POST | `maps/new` | `{map_name, difficulty, min_moves, grid}` | Stores a generated map; 409 if the name exists |
| POST | `maps/update-stats` | `{map_name, incr_played, incr_completed}` (bool) | Increments counters |
| POST | `maps/user-completed` | `{user_id, map_id, completation_strike}` | Career: inserts completion, `map_completed+1`, `best_score = max`; 409 if already completed |
| POST | `ranked/user-completed` | same | Ranked: inserts the completion if missing, updates only `best_score` |
| POST | `users/max-maps-completed` | `{user_ids: [..]}` (1–16) | `MAX(map_completed)` among users (Career difficulty) |


## `GameAPI` on the Godot side (`global_script/game_api.gd`)

| Function | Endpoint | Used by |
|---|---|---|
| `register_user(username, email, password, accept_terms)` | `auth/register` | AccountPanel; returns `{success, code, error, verification_email_sent}` |
| `open_legal_page(page)` | `/privacy`, `/eula` (web pages) | AccountPanel, FriendsMenu, Credits |
| `login_user(login, password)` | `auth/login` | AccountPanel; returns `{success, code, error, user}` and emits `login_completed` |
| `resend_verification_email`, `request_password_reset` | `auth/verify-email/resend`, `auth/password-reset/request` | AccountPanel |
| `refresh_session`, `restore_saved_session`, `ensure_fresh_token` | `auth/refresh` | Timer before expiry, auto-login at startup, before connecting to the game server and on resume |
| `logout` | `auth/logout` | AccountPanel |
| `delete_account(password)` | `auth/delete-account` | AccountPanel ("Delete account", after a confirmation step); on success forgets the session locally |
| `verify_token(token)` | `auth/verify` | Client (`ClientManager.update_user_data`, renews the session first if needed) and server (peer authentication) |
| `get_leaderboard`, `get_levels_leaderboard` | `leaderboard[/levels]` | LeaderboardPanel; with the access token when logged in, `me` is `{}` from an older server |
| `sync_skin` | `users/me/skin` | At every new session and when the character changes (lobby), only if the server has another one. A server that does not send `skin` with the user is an older one: nothing is sent |
| `get_uncompleted_map`, `create_map`, `update_map_stats` | `maps/...` | Server |
| `handle_game_completion`, `handle_ranked_game_completion` | `maps/user-completed`, `ranked/user-completed` | Server |
| `get_max_maps_completed` | `users/max-maps-completed` | Server (`Room.set_maps_completed`) |

Session handling on the client:

- The user stays logged in across restarts until they log out (or the server revokes the session).
  `GameAPI` owns the logged-in state: every new session (`_start_session`: login, refresh) sets
  `ClientManager.user_data` and `is_logged_in`; panels only listen to `login_completed`. (Until
  2026-11 the auto-login was applied only by the AccountPanel, which is not in the tree before it is
  opened, so every restart asked to log in again.)
- `auth_token` is the current access token (read by `ClientManager` when it sends
  `authenticate_peer`). A one-shot timer renews it 60 s before expiry; `ensure_fresh_token()` also
  renews it before connecting to the game server and when a phone app resumes (timers do not run while
  it is suspended).
- Only the refresh token is saved, in `user://settings.cfg` `[authentication] refresh_token`; the
  legacy `token` key is removed. At startup `restore_saved_session` exchanges it for a new session
  and emits `login_completed(true, user, true)`.
- Failures: only a 401 `invalid_token` forgets the session (logged out with "session expired"). A
  network error at startup or during a renewal keeps the saved token and retries every 30 s, and the
  first success after a startup still emits the auto-login. A profile refresh
  (`ClientManager.update_user_data`) failing for network reasons keeps the session; a game server that
  refuses the token logs out only if a renewal is refused too.
- Test: `tests/test_persistent_login.gd` (fake API on a local TCP port with rotating refresh tokens:
  restart, second restart, expired access token, offline startup then retry, network error on the
  profile, revoked session, logout).
- On the server (`--server`) every request carries `X-Internal-Token` from `INTERNAL_API_SECRET`.
- `_make_sync_request()` creates a temporary `HTTPRequest` per call (15 s timeout) and returns
  `{success, code, data, error}` (`code` 0 = network error).


## AccountPanel (`scene/panels/accountPanel/`, a lobby panel)

Login (username or email + password, "Forgot password?" link) and registration (username, email,
password, checkbox for age, EULA and privacy policy with links to both; checked on the client before
sending: username pattern, `@` and domain dot, length ≥ 8, box ticked; it is never ticked in advance).
After registering, the panel switches to the login form and tells the user to open the emailed
link. A login refused with `email_not_verified` shows "Resend confirmation email". Forgot password
and resend use the username/email field.
