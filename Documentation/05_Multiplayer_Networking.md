# 5. Multiplayer and networking

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.

The same room logic (`ServerManager` + `Room`) runs in two places:

| Mode (`ServerManager.mode`) | Where | Transport | Players | Accounts / saving |
|---|---|---|---|---|
| `DEDICATED` | Headless server (`--server`), Docker | WebSocket | Up to `MAX_PLAYERS` peers, many rooms | Login required, progress and leaderboards saved through the API |
| `FRIENDS_HOST` | Inside the host's game client ("Play with a friend") | EOS P2P (`EOSGMultiplayerPeer`) | Host + 1 friend, one room | No account, maps generated locally, nothing saved |


## Transport (dedicated server)

- `WebSocketMultiplayerPeer`. The game server listens on **port 7001** (plain WebSocket) inside
  Docker; clients connect to `wss://<api host>/ws` through the Caddy TLS proxy, which forwards `/ws`
  to the game server (chapter 6). The Godot server ignores the request path.
- The host is not hard-coded: it is the host of the API base URL resolved through the service registry
  (`ServiceRegistry.websocket_url_for(GameAPI.effective_api_base_url)`, chapter 6), so
  `https://iceskating.luigipennisi.dev/api/v1/` gives `wss://iceskating.luigipennisi.dev/ws`. With
  `LevelManager.use_local_server = true` the client uses `ws://localhost:7001`
  (`GlobalVariables.LOCAL_WEBSOCKET_URL`, no TLS).
- Connection timeout: 5 s (10 s on Web), handled by `ClientManager.setup_connection_timeout`.
- Godot high-level RPCs: autoloads have the same path (`/root/ClientManager`, `/root/ServerManager`,
  `/root/LevelManager`) on client and server, so `ClientManager.x.rpc_id(peer)` called by the server
  runs `x` on the client and vice versa.


## Play with a friend (EOS P2P, `FRIENDS_HOST`)

A no-login mode that keeps working without the VPS: one player hosts the room inside their own game
(host-authoritative listen server) and the friend joins with a short room code. Epic Online Services
(EOS, free) provides the anonymous login, the lobby that carries the code, NAT traversal and, when a
direct connection is impossible, Epic relay servers, so it works across different networks (mobile
data, home Wi-Fi). Not available on Web (no GDExtension there): the menu entry is hidden.

### Pieces

| File | Role |
|---|---|
| `global_script/friends_session.gd` (autoload `FriendsSession`) | UI-agnostic API: `host_room()`, `join_room(code)`, `leave()`, `is_available()`; signals `state_changed(state)` (`IDLE / STARTING / CREATING / HOSTING / JOINING / PLAYING`) and `failed(message)` (localized). `room_code` is set while hosting |
| `global_script/p2p/eos_service.gd` (`EosService`) | Thin wrapper over the EOSG `IEOS` singleton: platform setup, Device ID login, lobby create/search/join/leave, member status signal. Reaches the extension only dynamically (`Engine.get_singleton`, `ClassDB.instantiate`), so the project compiles and runs where EOSG is missing |
| `global_script/p2p/eos_options.gd` (`EosOptions`) | Option objects for `IEOS` calls (IEOS reads options with `Object.get`) |
| `global_script/p2p/room_code.gd` (`RoomCode`) | 6-character codes without look-alikes (`ABCDEFGHJKMNPQRSTUVWXYZ23456789`), normalization (case, spaces, dashes) |
| `scene/startMenu/script/friends_menu.gd` (`FriendsMenu`) | The lobby's "Play with a friend" panel (difficulty, Create room, the code and difficulty shown big while hosting, code + Join). Pure view over `FriendsSession`; closing the panel calls `FriendsSession.leave()`. Before the first use it shows the Epic notice (below) |
| `global_script/utils/legal_terms.gd` (`LegalTerms`) | Version of the EULA accepted on this device (`VERSION`, `are_accepted()`, `accept()`) |
| `addons/epic-online-services-godot/` | EOSG 2.3.1 native libraries (gitignored, `tools/install_eosg.sh`, chapter 8) |

### Flow

```
Host                                         EOS                                 Friend
────                                         ───                                 ──────
FriendsSession.host_room("hard")
  Device ID login (anonymous, once per launch) ───►
  create lobby (2 members, public, attributes
    CODE=K7P3QX, VERSION=3, DIFFICULTY=hard) ────►
  EOSGMultiplayerPeer.create_server("IceSkating")
  ClientManager.host_friends_room(peer, code, name, "hard")
    ServerManager.start_friends_host():
    mode FRIENDS_HOST, host = peer 1,
    room K7P3QX (saves_progress = false,
    fixed_difficulty = "hard")
  shows "Room code: K7P3QX"                                                      FriendsSession.join_room("k7p3qx")
                                                  ◄───── search lobby CODE == K7P3QX
                                                         check VERSION, free slots, read DIFFICULTY, join lobby
                                         ◄────── P2P connect (NAT traversal / relay) ─ create_client(socket, lobby owner)
_on_peer_connected ── connection_established ─────────────────────────────────►
                     ◄───── authenticate_peer("", "Player")  (never the account token)
                     ◄───── join_room("K7P3QX")
generate map locally (MapManager.generate_local_map, the host's difficulty)
start_game ──► host (local call) and friend ───────────────────────────────────►
```

From `start_game` on, the match is exactly the online one: same RPCs, same `LevelOnline`, same
prediction and server fixes. The host plays on the same machine that simulates the room.

### How the host is server and player at once

The host is peer 1, so every message between `ServerManager` and `ClientManager`/`LevelManager` is an
RPC to peer 1 for one side or the other. All these RPCs are declared `call_local`: `rpc_id(1, ...)`
from the host runs the function locally, with `multiplayer.get_remote_sender_id() == 1`, instead of
being sent. Nothing else in the room logic knows whether it runs on the dedicated server or in a
client. On the dedicated server `call_local` never triggers (nobody sends to itself).

Differences in `FRIENDS_HOST` mode, all in `ServerManager`:
- `authenticate_peer` accepts the peer by name without a token (like `use_local_server`);
- `join_room` only accepts the host's room code (no `ranked`, `quick_join`, new rooms);
- `_get_room_map` generates the map on the host (`MapManager.generate_local_map`, always the file
  `user://maps/friends_map.map`) instead of asking the API; `process_win_condition` calls no API;
- at most `FRIENDS_MAX_REMOTE_PEERS = 1` remote peer (a third one gets `server_full`);
- `start_game` carries the grid packed (`Room.pack_grid`: rows joined and deflated) instead of the
  Array: an EOS P2P packet holds ~1170 bytes and a raw grid is bigger from difficulty 3 (35×35 ≈ 1.5 KB;
  EOSG drops it with "Packet size exceeds limits" and the match never starts). Packed, the biggest
  maps (55×55) take 650–760 bytes. `ClientManager.start_game` accepts both forms, so the dedicated
  server (which still sends the Array) and clients of any version stay compatible; the RPC set is
  unchanged.

The client shows the levels won in the session (`ClientManager.friends_levels_completed`) instead of
the account total.

### Difficulty

The host picks it in the Friends panel before creating the room (`FriendsSession.DIFFICULTIES`):
Rising (`""`, the default: starts at 1 and grows with the levels won, like Career), Easy (1–2),
Medium (3–4) or Hard (5), the same ranges as Quick play (`LevelManager.difficulty_for_type`). It is
stored in `Room.fixed_difficulty` and read by `LevelManager.get_online_difficulty`. The friend learns it
from the lobby attribute `DIFFICULTY` (`progressive` / `easy` / `medium` / `hard`) before joining: the
join status and the HUD (next to the moves, both players) show it. No RPC carries it, so the dedicated
server protocol is unchanged; `FriendsSession.PROTOCOL_VERSION` is compared before joining (lobby attribute `VERSION`).

### Errors and disconnections

| Situation | What the player sees (`friends_*` / `connection_*` keys, it/en) |
|---|---|
| Web build, extension not installed, no credentials | Entry hidden (`FriendsSession.is_available()`); `friends_error_unavailable` if called anyway |
| No Internet / EOS unreachable during login or search | `friends_error_no_internet` |
| Code with a wrong format | `friends_error_invalid_code` |
| No lobby with that code (searched 4 times, 2 s apart: a just-created lobby can take a moment to become searchable) | `friends_error_room_not_found` |
| Lobby full (or full in the meantime) | `friends_error_room_full` |
| Friend on another protocol version (`FriendsSession.PROTOCOL_VERSION`) | `friends_error_version_mine` (the friend has a newer version) / `friends_error_version_friend` (an older one) |
| Lobby/peer creation or join fails | `friends_error_create_failed` / `friends_error_join_failed` |
| P2P connection not established in 20 s | `connection_timeout` |
| Host closes the room while the friend connects (lobby `CLOSED`) | `friends_host_left` |
| Host leaves during the match (`FriendsSession.goodbye`) | Back to the menu, `friends_host_left` |
| The connection drops during the match | Both see `LinkPanel` for up to 120 s, see "Reconnection" |
| Friend leaves during the match (`FriendsSession.goodbye`) | Host back to the menu, `game_other_player_disconnected` |

Leaving (`FriendsSession.leave()`, Back, end of match, any of the above) always goes through
`ClientManager.quit_connection()`, which stops `FRIENDS_HOST` mode, closes the peer and emits
`ClientManager.session_closed`; `FriendsSession` then destroys (host) or leaves (friend) the lobby.

### Reconnection

If the connection drops during a match the match is not lost (`FriendsSession`, "RECONNECTION" region):

1. **Host**: `ServerManager.keep_place_of_friend` keeps the room and marks `Room.absent_peer`; nothing is
   sent to that peer meanwhile. **Friend**: `FriendsSession.reconnect` opens a new connection to the same
   host (`make_client_peer`) every few seconds. Both have `link_lost = true`: `LinkPanel` covers the level,
   blocks the input and shows the seconds left (`RECONNECT_SECONDS`) and a button to leave.
   If the host has not noticed the drop yet, EOS joins the new connection to the old one without telling the
   host's game, which never answers. The friend gives up such an attempt after `RECONNECT_ANSWER_SECONDS`
   and closes it: that makes the host notice, and the next attempt works.
2. The new connection has a new peer id. The usual handshake runs up to `join_room`, where the host gives the
   friend their old place (`Room.readmit_peer`) and sends `start_game` with the grid as it is now.
3. Once the friend has loaded the level, `FriendsSession.restore_match` sends the positions (`(-1,-1)` = fell
   into a hole), the original grid for a retry, the levels won and the result if the match is over. If the
   host was loading the next level, both simply start it.

After 120 s without success both go back to the menu. The countdown stands still while the friend is
connected and loading. A player who leaves on purpose sends `goodbye` first, so the other one is not left
waiting. If the host closes the app the match is lost: there is no host migration. These RPCs are on
`FriendsSession`, not on `ServerManager` / `ClientManager`, so they do not touch the dedicated server.

### Epic notice

The mode needs no account, so nobody accepted the EULA by registering, and the EOS Developer Agreement (section 3.1) wants
the players to be subject to one. The first time, `FriendsMenu` shows a notice in place of Create and Join: what Epic receives,
that the friend may see the IP address, links to the EULA and the privacy policy, and a button that accepts the EULA.

- Nothing reaches Epic before that: EOS starts only in `FriendsSession._ensure_logged_in`, called by `host_room` and `join_room`,
  and `is_available()` only checks that the extension and the credentials exist. On Android `EOSSDK.init` runs at launch
  (chapter 8), but it only prepares the SDK on the device (context, key store, custom tabs).
- `FriendsSession` itself does not check the acceptance: the integration tests drive it directly. A new menu that calls it must
  check `LegalTerms.are_accepted()` first.
- Version and UTC time are saved in `user://settings.cfg` `[legal]`; another version asks again. **Bump `LegalTerms.VERSION`
  together with `data-version` in the backend's `eula.html`** (chapter 6).
- The texts (`friends_epic_*`) must agree with points 2 and 4 of the privacy policy. No age question: the policy lets who is
  under 14 play without an account.

Test: `tests/test_lobby_sheets.gd`.

### EOS identity

Login is anonymous with the EOS **Device ID** of the device (Connect interface): the first launch
creates an EOS user for the device, later launches reuse it. No Epic account, no personal data; the
display name is just `Player`. Credentials (product, sandbox, deployment, client id/secret) are read
at runtime from `res://eos_credentials.cfg` (gitignored, chapter 8). Two instances on the same PC
need two EOS users: the test passes `-- --eos-instance=2` to the second one, which uses its own EOS
cache (`user://eos-cache2`) and a new Device ID.

A login lasts one hour. EOS warns shortly before it expires (`connect_interface_auth_expiration`) and `EosService`
logs in again with the same Device ID, without touching the room or the match. If the renewal fails (e.g. the phone
was asleep), `EosService.is_logged_in()` sees the expired login and the next room logs in again.

### Tests

- `tests/test_friends_host.gd` (unit, in `run_tests.gd`): the room logic in host mode on an
  `OfflineMultiplayerPeer` (host = peer 1, its RPCs to itself run locally): room, local map
  generation, spawn, move, win without the API, leaving; room codes; CLI argument parsing.
- `tests/integration/run_friends_validation.gd`: host + friend + a third "intruder" process over a
  local WebSocket peer standing in for EOS (everything above `MultiplayerPeer` is identical): join by
  code, both players move, the intruder is refused, the host leaves and the friend is told.
- `tests/integration/run_reconnect_validation.gd`: two processes with the real level: the friend drops and
  finds everything as it was, drops for good, leaves on purpose.
- `tests/integration/run_eos_p2p_validation.gd` (needs Internet, EOSG and credentials): the same
  over real EOS between two instances on this PC: Device ID login, lobby by code, wrong code, P2P
  match, host leaving. Measured: login + lobby creation ~1.7 s; the whole test ~18 s.

### EOSG integration notes

- `IEOS` reads options with `Object.get`: a missing **string** option arrives as `"<null>"` (e.g. an
  invalid encryption key → `EOS_InvalidParameters`), so every string option IEOS reads is passed
  explicitly (`""` when unused). `EOS_Initialize` also rejects an empty product version.
- After `EOS_Connect_CreateUser` the EOSG P2P layer is not initialized (it only listens to successful
  login callbacks): `EosService.login` logs in again after creating the user.
- `EosService._exit_tree` releases and shuts down the platform: left to the extension's teardown,
  the process hangs or crashes at exit.
- SDK warnings are forwarded to the game log (`-- --eos-log=500` for verbose SDK logs).


## RPC catalogue

### Client → Server (`ServerManager`, all `@rpc("any_peer")`)

| RPC | Parameters | Effect |
|---|---|---|
| `authenticate_peer` | `auth_token, username` | Verifies the JWT via API, registers the peer in `authenticated_peers` |
| `join_room` | `room_id` | `ranked` / `single_player` / `new_private` / `quick_join` / room code |
| `notify_player_spawn` | `room_id` | "Level loaded": the server places the peer on the `I` tile of the room grid (`Room.get_spawn_position`) and sends that position to the other peer. The client position is never trusted |
| `share_player_skin` | `room_id, skin` | Cosmetic: relays the skin picked in the lobby (sent right after `notify_player_spawn`) to the other peer; unknown skins are dropped |
| `get_client_input` | `room_id, direction` | Simulates the move on the room grid. Ignored unless `direction` is one of the 4 unit vectors (`VALID_DIRECTIONS`), the peer has spawned and is `IDLE` |
| `retry_level` | `room_id` | Host only: resets the room and restarts the same map |
| `continue_next_level` | `room_id` | Host only, finished match only: loads a new map |

All RPCs in this catalogue are `call_local` (see "How the host is server and player at once").

### Server → Client (`ClientManager`, `@rpc("authority")`)

| RPC | When |
|---|---|
| `connection_established` | As soon as the peer connects → the client sends `authenticate_peer` |
| `authentication_successfull(player_data)` | Valid token → the client sends `join_room(current_room_id)` |
| `authentication_failed(status)` | Invalid token / API offline / not authenticated |
| `account_already_in_use` | The same username is already connected |
| `room_created(room_id)` | Private room created, waiting for the second player |
| `waiting_for_opponent` | Quick join queued |
| `room_full`, `already_in_room`, `room_not_found` | Join errors |
| `map_loading_failed` | Could not get/generate the map |
| `start_game(room_id, peers_id, host_peer_id, map_grid)` | Match start → loads `LevelOnline` |
| `receive_player_spawn(sender_id, pos)` | Partner spawned (`pos` = server-side spawn tile) |
| `receive_player_skin(sender_id, skin)` | Partner's skin → `ClientManager.peer_skins`; `LevelOnline.apply_skins()` gives the second colour style to the higher peer id when both wear the same skin |
| `restart_match` | After `retry_level`: reloads the scene |
| `handle_end_game(has_win, win_strike)` | End of match |
| `peer_disconnected(peer_id)` | The partner disconnected → back to menu |
| `server_full` | More than `MAX_PLAYERS` peers (dedicated) or a second friend (friends host): the connection is closed 1 s later |

### Server → Client (`LevelManager`, `@rpc("authority")`)

| RPC | Effect |
|---|---|
| `move_other_players(player_id, direction)` | The client animates the partner, computing their slide locally |
| `fix_player_position(player_id, grid_pos)` | Authoritative position at the end of a move: snap, ice breaking, special tiles |


## Rooms (`Room`, `global_script/utils/room.gd`)

`Room` is a `RefCounted` data object: it is freed as soon as it is removed from `ServerManager.rooms`
(and any pending movement timer bound to it has fired).

| Field | Meaning |
|---|---|
| `room_id` | 6 characters `[A-Z0-9]` (`generate_room_id`) |
| `peers_id` / `players_id` | Network IDs / DB user IDs (same order) |
| `host_peer_id` | Room creator; the only one allowed to Retry/Continue |
| `map_grid`, `map_grid_backup` | Current grid and copy for resetting |
| `map_name`, `map_id` | Reference to the map in the DB |
| `players_pos`, `players_state` | Positions and state `IDLE / MOVING / WAITING` per peer |
| `ice_to_break` | Per peer: `D` cells crossed during the current move |
| `direction_when_colliding_player` | Pending move when stopped against the partner |
| `match_state` | `NOT_STARTED / ONGOING / FINISHED`; inputs count only while `ONGOING` |
| `match_number` | Grows at every retry / next level: moves started in an older match are dropped |
| `is_ranked_mode`, `bonus_life_amount`, `match_completion_strike` | Ranked logic |
| `maps_completed`, `is_current_map_completed` | Career difficulty and double-counting guard |

Special position values: `(-2,-2)` = moving, `(-1,-1)` = fell into a hole.

### Matchmaking

- **single_player / ranked**: one-peer room, match starts immediately.
- **new_private**: room created, code shown to the host; the second player joins with the code.
- **quick_join**: a single `waiting_peer` variable; the first player waits, the second creates the room with them.

### Disconnection

`_on_peer_disconnected` removes the peer from `authenticated_peers` and `waiting_peer`, notifies the
partner (`peer_disconnected`) and **deletes the room**. The partner is sent back to the menu.
A move still in flight for a deleted room is dropped when its timer fires (`handle_player_arrive`
checks that the room is still registered and its `match_number` is the same).

If the client loses the server (`multiplayer.server_disconnected`: dedicated server down, friend host
gone) `ClientManager.leave_to_menu` closes the connection and returns to the menu with
`connection_lost` / `friends_host_left`.


## Authoritative movement and prediction

```
Local client                          Server                                Partner
────────────                          ──────                                ───────
calc_final_position(dir)  (prediction)
animate towards predicted cell
get_client_input(room, dir) ───────►  ONGOING, valid, spawned, IDLE?
                                      move_player() on map_grid
                                      state = MOVING, pos = (-2,-2)
                                      move_other_players ─────────────────► compute and animate
                                      timer(estimated duration)
                                      handle_player_arrive():
                                        fix if cell is occupied
                                        break_ice_tiles()
                                        pending move? → new move
                                        players_pos = final
◄──── fix_player_position ────────────  ───── fix_player_position ─────────►
                                        someone_on_exit → win
                                        player_on_hole → WAITING
                                        everyone_on_hole → loss
```

- The local client accepts no new input until it receives `fix_player_position` (`is_server_synced = false`).
- `move_player` slides at most `max(width, height)` cells, so it always terminates.
- Tests: `tests/test_room.gd` (unit) and `tests/integration/run_server_validation.gd` (local server +
  two clients over a real WebSocket: server-side spawn, invalid directions, input before spawning).
- If `move_player` returns the same cell (duration 0), the server sends `fix_player_position` immediately.
- The slide duration on the server is **estimated** with the client's acceleration constants; there is
  no real time synchronization.


## End of match and progress

`ServerManager.handle_end_game(room_id, has_win)` (ignored if the match is already over):
- win → `process_win_condition`: in Ranked it increments the streak (only if the map wasn't already
  completed in this session) and resets the bonus life; in every mode `maps_completed += 1` and a call to
  the API's internal listener:
  - Career: `update-stats` + `/api/v1/maps/user-completed` per player (increments `map_completed`, updates `best_score`);
  - Ranked: `update-stats` + `/api/v1/ranked/user-completed` (updates only `best_score`, records the map as completed).
- loss → if no bonus life is left and the map was never won, the reported streak is 0.
- `retry_level` in Ranked calls `process_loss_condition` (consumes the bonus life or resets the streak;
  free if the map was already won).

The client keeps its own copy of `bonus_life_amount` (`LevelManager`) for the UI. It changes only
when the server's `start_game`, `handle_end_game` and `restart_match` arrive, with the same rules
(`on_map_completed`, `on_match_restarted`), so the two agree. Tests: `tests/test_match_rules.gd`.


## In-game authentication

- The password is sent as typed over HTTPS; the API hashes it with Argon2id. The account's email must
  be confirmed before the first login (chapter 6).
- `authenticate_peer` carries the 15-minute access token (`GameAPI.auth_token`, renewed by a timer
  before it expires); the server checks it on the API's internal listener. Only the refresh token is
  saved, in `user://settings.cfg` `[authentication] refresh_token`, and exchanged for a new session at
  startup (`GameAPI.restore_saved_session`, auto-login).
- The game server accepts only one peer per username at a time. A peer that leaves while its token is being
  checked is not registered (`tests/integration/run_login_validation.gd`, with a fake API).

### Client and server versions

Godot does not deliver RPCs between scripts with different `@rpc` methods. So the dedicated server first sends
every client its `ServerManager.PROTOCOL_VERSION` as a raw packet (`send_bytes`), which always arrives, and
`ClientManager._on_peer_packet` compares it: a newer server → `connection_game_outdated` (update the game), an
older one → `connection_server_outdated` (try later). Servers from before this check send nothing and are
accepted; if they then do not answer the authentication within 20 s → `connection_no_answer`.
`tests/test_versions.gd` fails when those RPCs change and the version was not bumped.
