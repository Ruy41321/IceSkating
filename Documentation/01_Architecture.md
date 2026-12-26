# 1. Architecture

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.


## Components

```
┌──────────────────────────┐  wss://HOST/ws (Caddy on the VPS host)  ┌───────────────────────────────┐
│  Godot client            │ ◄────────── RPC (Godot high-level) ───► │  Game server (headless Godot) │
│  (Windows/Android/Web)   │                                         │  same project, --server       │
│                          │                                         │  ServerManager + Room         │
│  GameAPI ─ https://HOST ─┼───────────┐                             │  GameAPI ── :3001 + secret ─┐ │
└──────────────────────────┘           ▼                             └─────────────────────────────┼─┘
                         ┌──────────────────────────────────────────────────────────────┐           │
                         │ API (Node.js, one process)                                   │           │
                         │  public listener :3000 (via Caddy): accounts, leaderboards   │           │
                         │  internal listener :3001 (Docker network + X-Internal-Token):│ ◄─────────┘
                         │  peer token check, maps, completions                         │
                         └──────────────────────────────┬───────────────────────────────┘
                                                        ▼
                                              PostgreSQL 17 (iceskating)
```

- **A single Godot project** produces both the client and the dedicated server. Server mode is enabled
  by the `--server` argument (see `ServerManager._ready()` and `GameAPI.configure_api_url()`).
  All autoloads are loaded in both cases: the server also contains the UI code and the client also
  contains `ServerManager`.
- **The server does not instantiate gameplay scenes**: a match lives in memory as a `Room` object
  (an `Array` of strings for the grid + dictionaries of positions/states). Sliding is recomputed by the
  server on the grid (`ServerManager.move_player`).
- **The client** computes the same movement locally (prediction) and animates it; the server sends the
  authoritative position at the end of the movement (`fix_player_position`).


## Offline flow (Training)

1. Lobby (`StartMenu`) → Quick play → the user picks a difficulty → `LevelManager.difficulty_type`, `new_map = true`.
2. `LoadingScreen` generates (or loads) map `generated_map1`/`generated_map2` in `user://maps/`,
   fills a `BaseTileMap` and stores it in `LevelManager.tilemap`.
3. `LevelOffline` adds the tilemap, spawns `PlayerOffline` and **immediately starts generating the
   "reserve" map in the background** (double buffering: two names that alternate).
4. End of match → `OptionPanel.display_end_game()` → Retry (same map) / Next (reserve map).


## Online flow (Career / Ranked)

1. Login via the API (username or email, email confirmed first) → 15-minute access token in memory,
   rotating refresh token saved in `user://settings.cfg` (auto-login at the next start).
2. `ClientManager.become_client(room_code)` opens the WebSocket. `room_code` is one of:
   `ranked`, `single_player`, `new_private`, `quick_join` or a 6-character room code.
3. Server → `connection_established` → client sends `authenticate_peer(token, username)`.
4. The server verifies the access token on the API's internal listener (`/api/v1/auth/verify`) → `authentication_successfull`
   → the client calls `join_room(room_code)`.
5. The server creates/joins the `Room` and asks for a map none of the players has completed
   (`/api/v1/maps/uncompleted`), or generates a new one and registers it (`/api/v1/maps/new`).
6. `start_game(room_id, peers, host, map_grid)` to every peer → the client loads `LevelOnline`.
7. Every move: client → `get_client_input(room, dir)`; the server simulates it, notifies the other peer
   (`move_other_players`) and at the end of the slide sends `fix_player_position` to everyone.
8. Win/loss is decided by the server → `handle_end_game` → the host can Retry or Continue.

Full protocol details in [05_Multiplayer_Networking.md](05_Multiplayer_Networking.md).


## Friends flow (Play with a friend, EOS P2P)

No account and no VPS: the host's own game runs the room logic.

```
Host client                                   Epic Online Services              Friend client
FriendsSession ── Device ID login, lobby ───► lobby CODE=K7P3QX  ◄── search by code, join ── FriendsSession
ServerManager (FRIENDS_HOST, peer 1)  ◄═══════ EOS P2P (NAT traversal or Epic relay) ═══════► ClientManager
ClientManager + LevelOnline (host player)                                                    LevelOnline
```

1. *Play → Play with a Friend → Create Room*: `FriendsSession.host_room()` logs in anonymously
   (Device ID), creates a 2-member EOS lobby with the room code, starts `EOSGMultiplayerPeer` as server
   and `ServerManager.start_friends_host()`. The code is shown to the host.
2. The friend types the code: `FriendsSession.join_room()` finds the lobby, joins it and connects P2P
   to the lobby owner.
3. From the handshake on it is the online flow above, with the host's process as server: same RPCs
   (all `call_local`, so the host's calls to itself stay local), maps generated on the host, nothing saved.


## Relevant architectural choices

| Choice | Reason / effect |
|---|---|
| WebSocket instead of ENet | Works in the Web export too; desktop/mobile use the same transport |
| Friends mode on EOS (EOSG GDExtension) | Free, anonymous Device ID login, lobbies for room codes, NAT traversal + relays: works across networks and without the VPS. Not on Web |
| Room logic shared by dedicated server and friends host | One implementation of the rules; the host is peer 1 and `call_local` RPCs make its own calls local |
| Server without scenes | Many rooms in one process, minimal resource usage |
| Movement logic duplicated (client `PlayerBase` / server `ServerManager.move_player`) | Needed for prediction, but both implementations must be kept in sync by hand |
| Maps stored in the database, with a reserve of new ones generated in advance (chapter 4) | The DB backup is complete; no player waits for a generation |
| One API, two listeners | The public listener is behind Caddy (auth, leaderboard); the internal one writes stats, is never published and also requires a shared secret |
