# 2. Project structure

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.


## Folder tree

```
IceSkating/
├── README.md                 Public presentation of the game
├── Documentation/            This documentation
├── extra/                    README screenshots and diagrams
├── tools/                    install_eosg.sh (EOS native libraries), setup_android_eos.sh (Android Gradle template), android_deploy.cmd (build + install on the USB phone)
└── srcs/                     ◄ Godot project (open this folder in the editor)
    ├── project.godot         Configuration, autoloads, input map
    ├── export_presets.cfg    Presets: Windows, Linux (dedicated server), Android, iOS, Web
    ├── art/                  UI font (Fredoka) and project Theme, UI materials, shaders, palette/art_palette.gd (chapter 10)
    ├── assets/               Audio, character sprites, logo, generated tile atlases, UI icons, loading backgrounds
    ├── debug/                DEBUG_GUIDE.md / DEBUG_SYSTEM.md (logging system guide)
    ├── maps/test.map         Bundled fallback map, for when the generation fails (Windows, Linux and server exports)
    ├── addons/epic-online-services-godot/   EOSG native libraries (gitignored, tools/install_eosg.sh)
    ├── eos_credentials.cfg(.example)        EOS credentials for friends mode (the real file is gitignored)
    ├── global_script/        ◄ Autoloads (singletons) + utils/room.gd + p2p/ (EOS wrapper, room codes) + localization/ (texts)
    ├── art/theme/ui_theme.tres  Project-wide Theme (project setting gui/theme/custom): the UI font
    ├── licenses/             Licence texts of third-party components shown in the game (chapter 7)
    ├── art/fonts/            UI font (Fredoka, OFL) and its licence
    ├── tests/                Headless tests (excluded from exports, see chapter 8)
    ├── tools/art/            Tile painter/generator and screenshot tools for levels and lobby (chapter 10)
    └── scene/                ◄ Scenes and their scripts
```


## Autoloads (load order from `project.godot`)

| Name | File | Lines | Responsibility |
|---|---|---|---|
| `DebugManager` | `global_script/debug_manager.gd` | 170 | Logging with levels and categories (config in `debug_config.gd`) |
| `Settings` | `settings.gd` | 110 | Player settings (vibration, particles, frame cap, theme, swipe sensitivity, pause button, text size, level intro, high contrast) in `user://settings.cfg` [settings] (chapter 7) |
| `LocalizationManager` | `localization_manager.gd` | 105 | Six languages (texts in `global_script/localization/<code>.gd`), `get_text(key, args)`, `language_changed` signal |
| `GlobalVariables` | `global_variables.gd` | 142 | Local game server URL, scene paths, tile→atlas mapping, global flags, `d_*` logging shortcuts |
| `ServiceRegistry` | `service_registry.gd` | 131 | Client: resolves the backend base URL through the signed service registry, with cache and fallback (chapter 6) |
| `ClientManager` | `client_manager.gd` | 388 | Client side of networking: connection, RPCs received from the server, user state (`user_data`) |
| `ServerManager` | `server_manager.gd` | 849 | Room logic: peer authentication, rooms, matchmaking, movement simulation, end of match. Runs on the dedicated server (`DEDICATED`) or inside the host's client (`FRIENDS_HOST`) |
| `FriendsSession` | `friends_session.gd` | 199 | "Play with a friend": EOS login, lobby with room code, host/join/leave API and signals for the menus (chapter 5) |
| `GameAPI` | `game_api.gd` | 1143 | HTTP client for the APIs (auth, leaderboard, maps, completions), persistent token |
| `MapManager` | `map_manager.gd` | 732 | Current grid, `.map` parsing, generation (threaded/direct), fallback, map names |
| `LevelManager` | `level_manager.gd` | 201 | Match state: mode, difficulty, test flags, player list, movement sync RPCs |
| `AudioManager` | `audio_manager.gd` | 191 | Sound events and voices, bus volumes, music, ambience |
| `KeyNavigation` | `key_navigation.gd` | 65 | Keyboard and gamepad in the menus: input type in use, first focus of a menu, gamepad A/B (chapter 7) |

`global_script/utils/room.gd` → `class_name Room` (`RefCounted`): state of a match on the server (see chapter 5).
`global_script/utils/legal_terms.gd` → `LegalTerms`: EULA version accepted on this device before "Play with a friend" (chapter 5).
`global_script/p2p/`: `EosService` (EOSG `IEOS` wrapper), `EosOptions`, `RoomCode` (chapter 5).

### Test flags in `LevelManager`

| Variable | Effect |
|---|---|
| `test_specific_difficulty` | If > 0, forces the online difficulty |
| `play_always_with_main_map` | Offline: always replays the same map and does not generate the reserve |
| `use_fake_wins` | Automatic win after 3 s (offline and server) |
| `use_local_server` | Client connects to `localhost`; server skips token verification and the API |


## Scenes

| Scene | Script | Role |
|---|---|---|
| `scene/startMenu/StartMenu.tscn` | `script/start_menu.gd` | **Main scene: the lobby** (chapter 7). Tutorial rink in the background, main menu (Quick play / Play with a friend / Online), server status, account, side panels; hidden Server button and DebugPanel. Everything else is built in code |
| (built in code by `start_menu.gd`) | `script/lobby_style.gd` (`LobbyStyle`) | Lobby colours from the `ArtPalette` theme and the `Theme` of every lobby control |
| (built in code) | `script/ice_stage.gd` (`IceStage`) | A slab of ice with characters: idle, turning, celebrating, fallen in a hole. End of match, account, character, friends |
| (built in code by `start_menu.gd`) | `script/mini_map.gd` (`MiniMap`) | Small picture of a level, one example per difficulty on the Quick play cards |
| (built in code by `start_menu.gd`) | `script/lobby_skater.gd` (`LobbySkater`, extends `PlayerBase`) | The skater on the lobby rink: `PlayerOffline.tscn` without its camera, reports rink events for the hints |
| (built in code by `start_menu.gd`) | `script/friends_menu.gd` (`FriendsMenu`) | "Play with a friend" panel: difficulty, Create Room (code with a copy button, difficulty, the character next to a waiting silhouette) / code / Join, a view over `FriendsSession` |
| (built in code by `start_menu.gd`) | `script/skin_menu.gd` (`SkinMenu`) | "Character" panel: pick the skin (`PlayerSkins`), the worn one shown large |
| (built in code by `start_menu.gd`) | `script/online_menu.gd` (`OnlineMenu`) | "Online" panel: Career solo / duo (quick join, private room, code), Ranked; login and offline hints |
| `scene/loadingScreen/LoadingScreen.tscn` | `loading_screen.gd` | Offline only: generates/loads the map and builds the tilemap (`LevelTileMap.build`); shows the logo, the skater sliding and a tip (built in code) |
| `scene/levels/levelOffline/LevelOffline.tscn` | `level_offline.gd` (`LevelOffline`) | Training level |
| `scene/levels/levelOnline/LevelOnline.tscn` | `level_online.gd` (`LevelOnline`) | Online level: builds the tilemap from the received grid and spawns players |
| `scene/levels/tileMap/BaseTileMap.tscn` | `level_tile_map.gd` (`LevelTileMap`) | Draws a level from its grid: floor, shadow and wall layers, snow, vignette/fade overlay, day/night theme (chapter 10) |
| `scene/levels/tileMap/IceShards.tscn` | — | One-shot particles spawned when fragile ice breaks |
| (built in code by `LevelTileMap`) | `scene/levels/tileMap/tile_markers.gd` (`TileMarkers`) | High-contrast shapes over the special tiles (setting "high contrast") |
| `scene/player/playerOffline/PlayerOffline.tscn` | `player_offline.gd` | Training player |
| `scene/player/playerOnline/PlayerOnline.tscn` | `player_online.gd` | Online player (local or remote) |
| `scene/player/player_base.gd` | `PlayerBase` (CharacterBody2D) | Shared logic: keyboard/swipe input, slide computation, animations, holes, conveyors, `set_skin()` |
| `scene/player/player_skins.gd` | `PlayerSkins` | Skin list, saved choice (`user://settings.cfg` → `player/skin`), textures, co-op colour style rule |
| `scene/PlayerCam/PlayerCam.tscn` | `player_cam.gd` (`PlayerCam`) | Level camera: follows the player, plays the level intro from the exit, free camera (chapter 7); contains `CanvasLayer/OptionPanel` |
| `scene/panels/optionPanel/OptionPanel.tscn` | `option_panel.gd` (`OptionPanel`) | In-game HUD (moves, lives, pause) and menu (pause button / Esc / double tap): confirmations, end-of-match screen, volume; built in code |
| (built in code by `FriendsSession`) | `scene/panels/linkPanel/link_panel.gd` (`LinkPanel`) | Covers the match while the connection with the friend is down: seconds left, leave button |
| (built in code, lobby panel) | `scene/panels/accountPanel/account_panel.gd` (`AccountPanel`) | Login (username or email), register (with email confirmation, password typed twice, age/EULA/privacy checkbox), password reset, resend confirmation, logout, delete account (confirmation step with the password), skater card with the user's numbers |
| (built in code, lobby panel) | `scene/panels/basicPanel/basic_panel.gd` (`BasicPanel`) | Text pages: how to play, credits and licence texts (labels: section headings, entries, tile pictures) |
| (built in code, lobby panel) | `scene/panels/leaderboardPanel/leaderboard_panel.gd` (`LeaderboardPanel`) | Leaderboards sheet: Ranked / Career tabs, podium, list, the player's own place with the next goal (chapter 7) |
| (built in code by `start_menu.gd`) | `scene/startMenu/script/touch_scroll.gd` (`TouchScroll`) | Body of every lobby sheet: a ScrollContainer that a finger can drag from any control on it |
| (built in code, lobby panel) | `scene/panels/settingsPanel/settings_panel.gd` (`SettingsPanel`) | Options sheet: volumes (`audio_options_manager.gd`, also used by the in-game menu) and every `Settings` value |
| (built in code, lobby panel) | `scene/panels/languagePanel/language_panel.gd` (`LanguagePanel`) | Language selection |
| `scene/panels/debugPanel/DebugPanel.tscn` | `debug_control_panel.gd` | Runtime panel for log levels/categories |

### Player class hierarchy

```
CharacterBody2D
└── PlayerBase            (player_base.gd, 656 lines)  "virtual" methods meant to be overridden
    ├── PlayerOffline     (23 lines)   camera, win with animation, local end of match
    └── PlayerOnline      (185 lines)  sends input to server, position sync, player-player collision
```

Methods meant for override: `setup_player`, `setup_camera`, `should_process_input`,
`process_movement_request`, `on_movement_started`, `handle_exit_tile`, `is_position_occupied_by_other_player`,
`on_player_collision`, `handle_pre_movement_completion`, `on_grid_position_updated`, `_on_animation_finished`.

### Map generator (`scene/levels/levelOffline/map_gen/`)

| File | Class | Content |
|---|---|---|
| `map_constants.gd` | `MapConstants` | Directions, vectors, terrain characters |
| `map_gen.gd` | `Map_gen` (RefCounted, one per generation) | Entry point: per-difficulty config and attempts, with pauses (`generate_map`) or without, for threads (`generate_map_sync`) |
| `map_generation.gd` | `MapGeneration` | Builds a single random map |
| `map_pathfinding.gd` | `MapPathfinding` | Minimum path search |
| `map_terrain.gd` | `MapTerrain` | Simulates one move (slide, conveyors, fragile ice) |
| `map_io.gd` | `MapIO` | Writes `.map` files (`MapManager` reads them) |

Despite the folder name `levelOffline`, the generator is **also used by the online server**.


## Input map (`project.godot`)

- `ui_left/right/up/down`: arrows, WASD (physical keycode), joypad D-pad and stick.
- `belt_up/down/left/right`: actions **without keys**, injected via `Input.parse_input_event` when the
  player stops on a conveyor belt (see chapter 3).
- `pointing/emulate_touch_from_mouse=true`: swipes also work with the mouse.


## Rendering / display

`renderer = gl_compatibility` (also on mobile), `stretch mode = canvas_items` (`viewport` on phones, chapter 8), `aspect = expand`, ETC2/ASTC compression enabled,
clear color `#242435` (menus; levels use their theme background, see chapter 10).
