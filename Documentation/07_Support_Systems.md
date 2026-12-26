# 7. Support systems

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.


## Debug / logging

Files: `global_script/debug_manager.gd`, `global_script/debug_config.gd`, guides in `srcs/debug/`.

- Levels: `NONE(0) < ERROR(1) < WARNING(2) < INFO(3) < DEBUG(4) < VERBOSE(5)`.
- Categories: `PLAYER_INPUT, MENU, NETWORK, MAP_GENERATION, MAP_MANAGEMENT, GAME_STATE, ANIMATION,
  LEVEL_MANAGEMENT, AUTHENTICATION, ROOM_MANAGEMENT, RANKED_SYSTEM, PLAYER_MANAGEMENT, GENERAL, AUDIO, SERVER`.
  The code also uses unregistered categories (`LOCALIZATION`, `MAP_IO`, `FILE_SYSTEM`, `MAP_VALIDATION`, ...).
  Errors and warnings are printed whatever their category.
- Presets (`debug_config.gd`, picked by `DebugConfig.current_preset()`):
  - release exports (`template_release`): `RELEASE`, errors and warnings only; with `--server` `RELEASE_SERVER`, which
    adds the server's start (port), its rooms (created, joined, started, removed) and "Map reserve filled";
  - everything else (command line, editor, **debug exports**, so also the APK of `tools/android_deploy`): `CURRENT_PRESET`, now `CUSTOM`
    at level `DEBUG` with most categories, or `HEADLESS_SERVER` with `--server`.
- In code that runs every frame check `DebugManager.is_enabled(level, category)` before building the message.
- Usage: `GlobalVariables.d_error/d_warning/d_info/d_debug/d_verbose(msg, category)` or the shortcuts
  `d_network`, `d_map_gen`, `d_player_input`, ...
- `DebugPanel.tscn` lets you change level and categories at runtime.


## Audio (`AudioManager`)

- Sounds are listed in `EVENTS` (number of variations, voices, random pitch, vibration, bus). `play_game_sfx(event)` plays one with
  its vibration, `play_sound(event)` without, `play_ui_sound()` for the interface (`click`, `select` for
  choices, `start` for a match, `sheet_open`/`sheet_close`, `error`). A variation is never heard twice in a row.
- 12 voices shared by all the events, each with its own limit; when they are over, the oldest one stops. The same event twice within
  40 ms is heard once.
- `PlayerBase.play_sound()` is the way a player makes a sound: `PlayerOnline` plays the partner 9 dB softer and without vibration.
  The glide on ice is a loop owned by each player; it follows the speed and, being heard at every move, is quiet and
  sinks further within 0.6 s, with a different pitch each time (`update_glide_sound`).
- Tiles broken by one slide are heard one after the other, 80 ms apart and rising (`play_ice_chain`, at most 6); the tiles themselves
  break together, as before. The wall sound is stronger after a longer slide.
- `play_victory()` picks one of 4 versions: base, then from 3, 5 and 10 wins in a row (`win_streak`: the server's streak in Ranked,
  levels won in a row since the start in the other modes; a loss resets it).
- `record`: 1.9 s after a Ranked win with a streak longer than the saved best one, from 3 wins (`play_record`); the end of the victory
  gives way to it. `life_lost`: a restart that
  costs the bonus life. `belt`: a conveyor takes the skater. `player_bump`: against the partner, moving or not.
- Multiplayer, from states the client already knows: `friend_joined` when a match for two starts (not at every level) and when the
  friend is back, `friend_left` when they leave or the connection drops.
- `cave_drip`: a drop every 9-24 s over the ambience.
- Buses (`default_bus_layout.tres`): `Master` ← `Music`, `SFX`, `UI`; `Ambience` goes through `SFX`. The four sliders set the bus
  volumes. Defaults for who never touched them: master 0.8, effects 0.8, interface 0.6, music 0.5. Saved values are loaded at startup
  by `AudioOptionsManager.load_saved_volume_settings()` (`scene/panels/basicPanel/audio_options_manager.gd`), which also builds the
  sliders of the lobby (SettingsPanel) and of OptionPanel.
- Music (`MUSIC`): `lobby.ogg` in the lobby, `level_day.ogg` or `level_night.ogg` in the levels by theme (the same tune in two moods, in
  D like the victory). Changes fade; a retry or the next level does not restart the track; it steps back 10 dB for
  most of a win, a loss or a record. Ambience: a loop of cave air, by day or night theme.
- On the Web a looping track starts again when it ends (checked in Chromium). Bus effects do not play there: echo is baked into the files.
- As a server (`--server` or dedicated export) nothing is loaded or played.
- The files are generated: `tools/audio/make_sfx.py` (sounds, ambience) and `make_music.py` (music and every sound with
  notes: scores and mix as code); origin and licences in `assets/audio/SOURCES.md`. To hear the game without playing,
  `tools/AudioRecordLevel.tscn` plays two small levels headless and saves them as WAV. Test: `tests/test_audio.gd`.


## Settings (`Settings`, `global_script/settings.gd`)

Saved in `user://settings.cfg` `[settings]`, applied at once by `Settings.set_value(key, value)`; wrong
types or values (hand-edited file) fall back to the defaults. Shown in the lobby's Options sheet
(`SettingsPanel`, one segmented row of choices under each label so long translations wrap instead of
overflowing).

| Key | Values (default) | Effect |
|---|---|---|
| `vibration` | on/off (on) | `Input.vibrate_handheld` on bump 25 ms, ice break 40 ms, win 120 ms; phones only (`OS.has_feature("mobile")`, Android export permission `VIBRATE`) |
| `particles` | on/off (on) | Falling snow, ice shards (`LevelTileMap`) and the skate spray (`PlayerBase`) |
| `fps_limit` | 30 / 60 (60) | `Engine.max_fps` (never on the dedicated server, which keeps its own cap) |
| `theme` | auto / glacier / midnight (auto) | `ArtPalette.current_theme()`: auto follows the local time |
| `swipe_sensitivity` | low / normal / high (normal) | Minimum swipe: 80 / 50 / 30 px (`Settings.swipe_distance()`) |
| `show_pause_button` | show/hide (show) | The in-game pause button; Esc and double tap always open the menu |
| `text_size` | small / normal / large (normal) | Every font size × 0.85 / 1 / 1.15 (`Settings.font_size()`, used by `LobbyStyle` and the few size overrides) |
| `camera_zoom` | number (1.0) | Zoom on the player, chosen in the level with two fingers or the wheel (see "Camera"); not in the Options sheet |
| `level_intro` | on/off (on) | The camera shows the exit when a new map opens (see "Camera") |
| `high_contrast` | on/off (off) | `TileMarkers` over the special tiles: yellow dashed frame on cracked ice, black disc in a white ring for holes, white arrows on conveyors, white star on the exit; shapes, not colours, tell them apart |

Keyboard and gamepad: see the next section. Theme, text size, contrast and particles change the look: the lobby rebuilds itself and opens
the Options sheet again (`start_menu.gd` `_rebuild`). Test: `tests/test_settings.gd`.


## Keyboard and gamepad

| | Keyboard | Gamepad |
|---|---|---|
| Move the skater or the focus | Arrows, WASD (arrows only while typing) | D-pad, left stick |
| Confirm / back | Enter or Space / Esc | A / B |
| In-game menu | Esc | Start (B closes it, never opens it) |
| View, zoom, back to the skater | Mouse (see "Camera"); arrows and WASD while the camera button is on | Right stick, triggers, press the right stick; without a right stick: Select, then the directions, Select to go back |

- **Lobby**: the directions move the tutorial skater until Enter, Tab or A moves the focus to the main menu
  (`start_menu.gd` `enter_menu`); Esc or B on the menu, or any click or tap, gives them back (`leave_menu`). With a
  gamepad connected the lobby starts on the menu. A sheet opens with its first control focused and returns the focus
  to the button that opened it; in the text sheets (`TEXT_SHEETS`) up and down scroll, left and right move between the links.
- **`KeyNavigation`** (autoload) knows whether keys or a pointer are in use: a menu opened by touch shows no focus
  until the first key (`start_focus`). It also adds the gamepad's A and B to `ui_accept` and `ui_cancel`, which Godot
  leaves without one.
- **Dead zone**: worn sticks do not come back to the centre. The right stick and the triggers ignore the first 30%
  (`KeyNavigation.DEAD_ZONE`), the left stick needs 60% to move the skater and 50% to move the focus.
- **Pads read wrongly on Windows**: SDL (inside Godot) takes some unofficial pads for an Xbox 360 one and mixes up
  their data: moving a stick presses random buttons (seen on a Nacon GC-100XF, `11c9:55f0`). Starting the game with
  the environment variables `SDL_JOYSTICK_HIDAPI_XBOX=0` and `SDL_XINPUT_ENABLED=0` reads it correctly (`tools/play_with_pad.cmd`). The game cannot
  set them itself: SDL reads them before any script runs.
- **Stick**: it sends many events while it is held, so `PlayerBase.get_stick_flick` turns it into one move for each
  new direction.
- New menus: put the controls in containers (Godot finds the neighbours) and call `KeyNavigation.focus_first` when
  they open. Test: `tests/test_key_navigation.gd` (real input events, every menu button reachable).


## Localization (`LocalizationManager`)

- Languages: Italian `it`, English `en`, Spanish `es`, French `fr`, German `de`, Brazilian Portuguese
  `pt_BR`. One file per language, `global_script/localization/<code>.gd` (`const TEXTS`, ~236 keys, same
  order as `en.gd`); Godot's translation system (`.po`/`.csv`) is **not** used. French uses non-breaking
  spaces before `: ! ? ;`.
- First launch: the device language when it is one of these (`OS.get_locale()`, any `pt_*` → `pt_BR`),
  Italian otherwise; then the language picked in the lobby (saved). The language list shows each name in
  its own language; the top bar chip shows two letters (`get_short_code`).
- `get_text(key, args)` applies `%` with the arguments and falls back to English, then to the key;
  `get_error_message(code)` translates API error codes. The backend's emails and their web pages exist in the
  same six languages (backend repo: `docker/api/src/mailer.js`, `docker/api/public/auth.js`).
- Language change → `language_changed` signal; every panel refreshes its texts.
- Key prefixes: `menu_`, `game_`, `account_`, `error_`, `settings_`, `info_`, `credits_`, `legal_`, `friends_`,
  `lobby_`, `loading_`, `connection_`, `option_`, `hud_`, `camera_`, `leaderboard_`, ...
- Adding a text: add the key to every file (`tests/test_localization.gd` fails otherwise, and checks the
  `%s`/`%d` placeholders match). Long German texts are the overflow check: labels autowrap, buttons in
  segmented rows wrap their text.


## Local persistence (`user://settings.cfg`)

| Section | Keys | Written by |
|---|---|---|
| `authentication` | `refresh_token` (the legacy `token` key is removed) | `GameAPI._save_refresh_token` |
| `legal` | `accepted_version`, `accepted_at` (UTC) | `LegalTerms` (EULA accepted before "Play with a friend", chapter 5) |
| `service_registry` | `api_base_url` | `ServiceRegistry` (last verified backend URL) |
| `user_data` | (only erased, never written) | `GameAPI.clear_saved_user_data` |
| `localization` | `language` | `LocalizationManager.save_language_preference` |
| `settings` | see "Settings" above | `Settings.set_value` |
| `audio_settings` | `master_volume`, `sfx_volume`, `ui_volume`, `music_volume` | `AudioOptionsManager` |
| `lobby` | `tutorial_done` (the exit of the lobby rink was reached once: no more hints) | `start_menu.gd` |

Other files in `user://`: `maps/*.map` (generated maps).


## UI and menus

- **Lobby** (`StartMenu`, see below). The hidden `Server` button (only with `use_local_server`) starts
  the dedicated server from a client (debug); the lobby is then reloaded without its UI.
- **OptionPanel** (inside `PlayerCam/CanvasLayer`, built in code in the lobby style: `LobbyStyle` colours of
  the current theme, frosted-glass card, 60 px buttons for touch):
  - HUD (top left): moves counter and, in Ranked, the bonus lives; camera button (see "Camera")
    and pause button (top right).
  - Menu card: opens with the pause button, `ui_cancel` (Esc) or a double tap (≤ 0.3 s, ≤ 100 px).
    Views: pause (Continue / Retry / Volume / Back), Yes/No confirmation for Retry and Back, volume
    sliders (`AudioOptionsManager`), end of match (see below). Online only the host has Retry/Next enabled; only the panel of
    the local player's camera shows the HUD and reacts to input.
  - End of match (`display_end_game`): a wider card with the player's character on an `IceStage`, celebrating under ice
    confetti or in the water of a hole, in the colours worn in that match. Next to it big number tiles
    (`LobbyStyle.stat_tile`), the most important first: Training = moves; Career and friends = moves and levels completed;
    Ranked = streak and moves. Moves only when won; a loss shows the lives (drawn hearts, a cracked outline for a lost
    one) in Ranked and a tip in Training, Career and friends. Then Next level (won) / Retry / Back.
  - The next Ranked goal under the streak comes from the leaderboard (`fetch_ranked`, not awaited): its line is reserved
    from the start so that the buttons do not move, and stays empty without an answer.
    `LeaderboardPanel.goal_after_match` moves the player up in the rows when the server has not saved the new streak yet.
    In a solo match a fall can end the match locally before the server's message: the streak is added when that arrives.
  - Screenshots of every state, both themes and sizes: `tools/art/CaptureIngameUi.tscn` (chapter 10). Test:
    `tests/test_end_of_match.gd`.
- `GlobalVariables.is_option_panel_open` / `last_option_panel_close_time` prevent the tap that closes the
  menu from being read as a swipe. The flag is cleared when the OptionPanel leaves the tree (Back to menu,
  end of match), otherwise the lobby's skater would ignore every input after a match.
- Touch: `PlayerBase._input` drops the touch being tracked whenever input is not accepted (a menu or lobby
  panel is open). Godot delivers the emulated mouse release (which presses a button) before the touch
  release, so a tap that opens a panel ends after the panel is open; without this, closing the panel with
  a second tap (e.g. on Back) turned the first tap's start and the second tap's end into a swipe.
- Lobby, loading screen and in-game menu share one theme (`LobbyStyle.make_theme`) and the project-wide
  UI font (Fredoka, from `art/theme/ui_theme.tres`, chapter 10), `frost.gdshader` for the glass panels.
  `SegmentButton` is the style of segmented choices (settings, leaderboard tabs, friends difficulty). In-game art style, palettes and shaders: [chapter 10](10_Art_Style.md).


## Lobby (`scene/startMenu/`)

Landscape screen (Android is locked to landscape, chapter 8), built in code by `start_menu.gd` with the
colours of the current day/night theme (`LobbyStyle.colors(ArtPalette.current_theme())`).

| Part | What it does |
|---|---|
| Rink (background) | A real `BaseTileMap` (`LevelTileMap.build(RINK)`, scale 2) with theme, shaders and snow; the playable part is on the right, columns 0–12 are scenery under the menu |
| Skater + hints | `LobbySkater` (the real `PlayerBase` rules): arrows/WASD or a swipe move it while no panel is open. Each mechanic explains itself in a hint card the first time it happens: `slide`, `snow`, `belt`, `fragile`, `hole`, `exit` (`lobby_hint_*` keys). Hole or exit → the rink is rebuilt and the skater respawns. Reaching the exit sets `lobby/tutorial_done`: later runs show no hints |
| Main menu (left) | Title with the ice sheen, three "slabs": Quick play (difficulty panel → Training), Play with a friend (hidden where `FriendsSession.is_available()` is false, e.g. Web), Online; then Options / Info / Credits / Quit |
| Top bar | Server status pill (`GameAPI.check_api_status()`, every 30 s, tap to retry; "Local server" with `use_local_server`), character (skin, `SkinMenu`), leaderboards (one sheet, Ranked / Career tabs), language, account (username when logged in). When the bar would reach the menu (long translations, narrow window) the character and leaderboard chips show only their icon (`_fit_top_bar`, text kept as tooltip) |
| Server down | Red pill, the Online slab reads "Server offline", a banner and the Online panel point to Play with a friend / Quick play |
| Side panel | Every sub-menu (`open_sheet(key)`: quick, friends, online, account, options, language, skin, info, credits, licenses, leaderboard) slides in from the right on frosted glass (`frost.gdshader`). Back, Esc or the same slab close it; closing Friends leaves the EOS room, closing Online drops a connection still being set up |
| Status toast | The label `ClientManager` writes connection messages to (`connection_status_label`); tap to dismiss |

Scrolling: the sheet body is a `TouchScroll`. Buttons, text fields, panels and `RichTextLabel`s stop the
pointer by default, so on a phone the finger press never reached the ScrollContainer and no sheet
scrolled (the mouse wheel did). `TouchScroll` makes every control added to it pass the press on; sliders
keep the drag; `LineEdit` always consumes the press, so its drag events scroll directly. A 12 px
deadzone separates a tap from a drag, and a sheet always opens at its top. Use `TouchScroll` for any new
scrolling panel. Test: `tests/test_touch_scroll.gd` (real touch and wheel events on every sheet).

Leaderboards (`LeaderboardPanel`), the same layout for Ranked (best streak) and Career (levels completed):

- **Podium** with the characters of the first three (`user.skin`, the default one when unknown); the player's own is
  always the one worn now. The medal follows the position, so players with the same score get the same step, and
  every first a crown. Free steps show a shadow and an invitation.
- **List** from the fourth on (50 rows are loaded). It is the only part that scrolls: the panel is as tall as the sheet
  (`_sheet_holder` expands). With keys or a gamepad it takes the focus when there is something to scroll.
- **Own place**, always visible: position, score, next goal and Play (Online sheet), or an invitation to log in. The goal
  is one more than the closest higher score: the streak to reach in Ranked, the levels still missing in Career.
  It comes from the server's `me`; an older server does not send it and the loaded rows are used (then the Career
  position is unknown outside them).
- Names shrink to fit, then end with an ellipsis; the other texts of the own place must fit in every language, with the
  largest text too (checked by the test). The characters hop on at the opening, not with "Snow and particles" off.
- Test: `tests/test_leaderboard.gd`. Screenshots of every state: `CaptureLobby.tscn`, shots `leaderboard*`.

Sheets with the characters. They share `IceStage` (chapter 10) and the tiles of `LobbyStyle`; everything fits without
scrolling in every language and text size, except the registration with the largest text (`tests/test_lobby_sheets.gd`):

- **Quick play**: three cards, each with an example map (`MiniMap`, drawn with the tiles of the theme), the size and the
  fewest moves its maps need (from `Map_gen.get_difficulty_config`).
- **Account** (`AccountPanel`): logged out, the character and the reasons to sign up; the registration has smaller fields so
  that it fits with the checkbox and both links; logged in, a skater card (character, name) and three tiles (levels
  completed, best streak, rank, "–" without one). Delete account is a link under Log out, its confirmation asks for the
  password. If the server refuses the session while the card loads, the sheet goes back to Log in and says so.
- **Character** (`SkinMenu`): the worn one large, breathing and turning, the others as thumbnails. A choice is worn at once
  and the sheet stays open.
- **Play with a friend**, while hosting: the code, a button that copies it and says so for 2 seconds, the player's
  character next to a silhouette. `ClientManager`'s message is hidden, because it repeats the sheet and covers it. The first
  time the sheet shows the Epic notice instead (chapter 5); with the largest text it scrolls.

How to play and Credits (`BasicPanel`): short sections of entries (name + one or two plain sentences,
tile pictures of the current theme). Write new texts in Italian first and adapt them, not word by word.
Credits: Luigi Pennisi (programming, the only person on the project), Claude as the AI tool used for
improvements, graphics and polish, Gemini for the logo, title and cave pictures, third-party components with licence, and thanks to Giuseppe Vigilante
for the graphics of the initial prototype (nothing of it is left in the game). Its "Legal" section opens the EULA and
the privacy policy in the browser (`GameAPI.open_legal_page`), on the host of the API or on
`ServiceRegistry.DEFAULT_WEBSITE` when that is unknown (offline); Italian for `it`, English for the other languages.

**Licences** (sheet `licenses`, opened from Credits; Back returns there): the full texts, always in English, of Godot
(`Engine.get_license_text()`), EOSG (`licenses/eosg.txt`, a copy of the addon's `LICENSE.md`, which is gitignored: update it with
EOSG), Fredoka (`OFL.txt`), the components inside Godot (`Engine.get_copyright_info()` and `get_license_info()`) and the third-party code inside
the EOS SDK (`licenses/eos_sdk.txt`: `ThirdPartyNotices` of the SDK zip, which EOSG leaves out, converted to UTF-8; checked with 1.19.1.2, the version in EOSG 2.3.1: compare it again when EOSG is updated). A new
component with a licence that asks for its text goes in `srcs/licenses/` and in `BasicPanel.show_licenses()`. Godot exports no
`.txt` file by default: every client preset names them in `include_filter`. The page is long (about 230,000 characters), so its labels
are added a few per frame. Test: `tests/test_licenses.gd`.

Main menu buttons have no keyboard focus, so arrow keys move the skater instead of the menu focus.
Launch: the boot splash (`assets/logo/boot_splash.png` on `#1b2a41`, project settings
`application/boot_splash/*`) is followed by the lobby fading in from the same colour (first lobby only).
The loading screen of Training (`scene/loadingScreen/`) uses the lobby theme over the ice cave of the current theme: logo and "ICE SKATING"
wordmark with the ice sheen, "Building the rink…", the player's skater sliding on a strip of ice and a
random gameplay tip (`TIPS`).
Online modes call `require_login()`: without an account the Account panel opens with a hint.
Screenshots of every state and of the tutorial route: `tools/art/CaptureLobby.tscn` (chapter 10);
`UI_LANGS=it,en,es,fr,de,pt_BR` captures every language, `UI_SIZES=phone` only one screen size,
`UI_TEXT_SIZE=2` the largest text; `*_bottom` shots are scrolled to the end. The in-game tool (`CaptureIngameUi.tscn`) takes
the same variables and also shoots the friends HUD, the high-contrast tiles and the loading screen.
Test: `tests/test_lobby.gd` (tutorial route with the real movement rules, hints, panels, a sheet closed by
touch does not move the skater, the skater takes input after a match, registration password check and acceptance of the terms,
delete-account confirmation step).


## Camera (`PlayerCam`)

`scene/PlayerCam/player_cam.gd`: Camera2D child of the player but `top_level`, so it moves on its own. It computes
centre and zoom every frame (`_look_at`) instead of using Camera2D's limits and smoothing: `clamp_to_map()` keeps the
view inside the map at every zoom and window size, and centres the map on an axis where it is smaller than the view.
`activate()/deactivate()` hand the view to the partner in co-op after a fall. Its `CanvasLayer` (OptionPanel and the
button at the bottom) is on layer 2, above the level overlay (vignette/fade, layer 1).

| Mode | View | Leaves it |
|---|---|---|
| `FOLLOW` | Glides to the player at the chosen zoom (`follow_zoom()`) | — |
| `INTRO` | Opening of a level, 3.8 s: close on the exit (1 s), out to the whole map, in on the player. HUD hidden, "tap to skip" button | End, tap, key, or end of the match |
| `FREE` | Dragged away from the player | "Back to the skater" button, or the player's next move (`PlayerBase.start_movement`) |

- **Intro**: the level calls `play_intro()` on the local player's camera, in every mode. It plays once per map: the last
  map shown is compared with `MapManager.map_grid_backup`, so a retry does not repeat it. Off with the setting
  `level_intro`, and after a friends-mode reconnection (`FriendsSession.link_lost`). It is only local: nothing is sent, the
  partner's moves are applied as usual meanwhile. The tap or key that skips it is consumed.
- **Zoom**: from the whole map (`min_zoom()`) to 2.5, with two fingers or the wheel. Around the player in `FOLLOW`, around
  the fingers or the pointer in `FREE`. It never goes back by itself: moves, retries and the next levels keep it, and it
  is saved as the setting `camera_zoom` when the camera is left. A small map may limit it without changing the choice.
- **Drag**: `FREE` starts after `PAN_START` pixels, so a pinch alone does not leave the player. The button to go back is
  hidden while the view is where `FOLLOW` would put it (e.g. the whole map is visible).
- **Camera button** (four arrows, next to the pause button; `OptionPanel.is_camera_locked()`): while it is on the player
  does not move and one finger, or the left mouse button, drags the view. The double tap is off meanwhile. It is off again
  at every new level.
- **Without the button, touch**: two fingers zoom and pan. From the second finger until every
  finger is lifted `blocks_movement()` is true and the player drops its touch (`PlayerBase.is_camera_busy`), so a
  two-finger gesture never becomes a swipe; OptionPanel does not count it as a double tap either.
- **Without the button, mouse**: a drag with the right or middle button pans (the left button is
  the emulated finger: swipes).
- A co-op player who fell and watches the partner can use the free camera too; the partner's moves do not end it.
- Ignored while the menu is open or the friend's connection is down.

Test: `tests/test_player_cam.gd` (real level and real touch, key and mouse events). Screenshots: `intro_*` and `free_*`
shots of `tools/art/CaptureIngameUi.tscn` (chapter 10).


## Player animations

Skins `assets/character/rendered/skin_<skin>_<style>.png` (chapter 10, "Player"), one row of 18 frames of 192 px.
`AnimationPlayer` with idle/walk animations per direction; falling and leaving through the exit are in `PlayerFinale` (chapter 10). On ice the walk animation is paused (slide effect);
on ground it resumes. A soft shadow (`Sprite2D/Shadow`) and an ice spray while sliding (`SkateSpray`)
are described in chapter 10.
