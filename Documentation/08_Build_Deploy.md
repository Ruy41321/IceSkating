# 8. Build and deploy

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.
>
> Sections left out of this chapter: Export presets (`srcs/export_presets.cfg`); EOS setup ("Play with a friend"); Testing on an Android phone over USB; Running the dedicated server; Configuring endpoints; Distribution.

## Requirements

- **Godot 4.5** (`project.godot` was bumped from 4.4 to 4.5), **Compatibility renderer** on every platform
  (required by the Web export, lightest on low-end Android).
- Docker + Docker Compose for the backend.
- Screen: landscape only. `display/window/handheld/orientation = 4` (sensor landscape: both landscape
  directions, never portrait), logical height 648 px with `expand` (1152 wide at 16:9, more on wider screens).
  Resolution of the drawing, `display/window/stretch/mode`: `canvas_items` on computers, so text, UI and tiles are
  drawn at the window's own resolution up to 4K; `viewport` on Android, iOS and phone browsers (`.mobile`,
  `.web_android`, `.web_ios` overrides), so they draw 648 lines and scale them up (chapter 10, "Performance").


## Tests

Headless GDScript tests in `srcs/tests/` (excluded from every export preset with `exclude_filter="tests/*"`).
Run them from the repository root:

```bash
# Unit tests: every res://tests/test_*.gd (pathfinding, Room/move_player, friends host mode, service registry, all scripts compile).
# A script error during a test counts as a failure
godot --headless --path srcs --script res://tests/run_tests.gd
#   Only some files: add  -- test_lobby.gd,test_leaderboard.gd
# Integration: starts a local server (port 7101) and a partner client, plays a co-op match
godot --headless --path srcs --script res://tests/integration/run_server_validation.gd

# Live: the real service registry (needs Internet) + fallback to the cache / no cache when unreachable
godot --headless --path srcs --script res://tests/integration/registry_live.gd
```

Friends mode (chapter 5):

```bash
# Host + friend + intruder over a local WebSocket stand-in for EOS
godot --headless --path srcs --script res://tests/integration/run_friends_validation.gd
# Live EOS P2P between two instances on this PC (needs Internet, EOSG installed + --import, credentials)
godot --headless --path srcs --script res://tests/integration/run_eos_p2p_validation.gd
```


Account flow end to end (real `GameAPI` + real game server over WebSocket: registration with and without accepting the terms, login,
refresh, auto-login, game server authentication, start of a solo Career match, account deletion).
Against the local dev stack, with emails read from Mailpit (use `127.0.0.1`: Godot may resolve `localhost` to IPv6):

```bash
godot --headless --path srcs --script res://tests/integration/run_account_flow.gd -- --api=http://127.0.0.1:8080/api/v1/ --ws=ws://127.0.0.1:8081 --mailpit=http://127.0.0.1:8025
```

Against production (registry lookup, `wss://…/ws`) with an already verified account (add
`--delete-account` only for a throwaway account: it is deleted at the end):

```bash
ICE_TEST_LOGIN=<user> ICE_TEST_PASSWORD=<password> godot --headless --path srcs --script res://tests/integration/run_account_flow.gd -- --api=registry
```

Exit code 0 = passed. The server integration test generates a map in the local `user://maps/` like
the `Server` button does; the account test restores `user://settings.cfg` at the end. A fresh
worktree needs one `--import` run first (class cache in `srcs/.godot`).
