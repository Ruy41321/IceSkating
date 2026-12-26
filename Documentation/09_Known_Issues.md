# 9. Known issues and tech debt

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.
>
> Sections left out of this chapter: Backend and infrastructure; Structural gaps.

## Map generation

| # | Sev. | Issue | Effect |
|---|---|---|---|
| G2 | 🟡 | Distances are indexed by `(x, y, dir)` ignoring the broken-ice state (each state keeps the ice of the first cheapest path that reached it) | The returned path is always valid and its cost exact, but with fragile ice a cheaper path (or the only path) needing a different broken-ice state can be missed: `min_moves` may be overestimated or a solvable map discarded. Exact on maps without fragile ice |
| G4 | 🟡 | `min_moves` counts direction changes: two consecutive moves in the same direction (e.g. after a `T`) cost 0 | Perceived difficulty differs from the metric |


## Play with a friend (EOS P2P)

| # | Sev. | Issue | Effect |
|---|---|---|---|
| P2 | 🟡 | The host is authoritative and runs a client the player controls | A modified host can cheat; harmless since nothing is saved in friends mode |
| P3 | 🟡 | No host migration | A dropped connection is restored (chapter 5, "Reconnection"), but if the host closes the app, or Android ends it in the background, the match is lost |
| P4 | 🟡 | Maps are generated on the host device in GDScript | The first map of a room takes up to a few seconds on slow phones; the next ones are prepared during the match |
| P5 | 🟡 | The EOS client id/secret ship inside the game (`eos_credentials.cfg`) | Normal for EOS client credentials: keep the client policy minimal (`FriendsLobbyPolicy`, three Lobbies actions, chapter 8; nothing that needs a trusted server) |
| P6 | 🟡 | A wrong room code is reported only after 4 searches (~8 s) | Needed because a just-created lobby is not searchable at once; the UI shows "Looking for room…" meanwhile |


## Client

| # | Sev. | Issue | Where |
|---|---|---|---|
| C1 | 🟠 | Slide logic implemented twice (client `PlayerBase.process_tile_movement`, server `move_player`) plus a third time in the generator (`MapTerrain.simulate_move`) | Every new tile must be added in 3 places |
