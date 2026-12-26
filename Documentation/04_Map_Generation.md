# 4. Procedural map generation

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.

Code: `srcs/scene/levels/levelOffline/map_gen/` + orchestration in `global_script/map_manager.gd`.
The same generator is used by the client (Training) and by the server (Career/Ranked).


## Pipeline

```
MapManager.generate_map_threaded(name, difficulty)
  ├─ _is_threading_supported()   desktop/mobile: yes; web: real test with a thread
  ├─ thread → Map_gen.generate_map_sync()      (up to 3 attempts, backoff 0.5 s / 1 s)
  └─ or     → Map_gen.generate_map() (async)   yields a frame every 10 attempts (browser)
        └─ _try_attempts()  up to 1000 candidate maps, shared by both:
              MapGeneration.generate_single_map()
              MapPathfinding.calculate_min_moves_and_path()
              accepted if min_moves ∈ [config.min_moves, config.max_moves]
        └─ MapIO.save_map_to_file()  →  user://maps/<name>.map
  └─ MapManager.is_valid_map()  validates the written file
```

If everything fails, `MapManager.get_fallback_map_name()` picks a random valid map already present in
`user://maps/` or `res://maps/`; as a last resort it writes `emergency.map` (a trivial 9×5 map).

Each generation has its own thread and `Map_gen`, so several rooms can generate at the same time. When the game
closes, `Map_gen.is_closing` makes them give up and `MapManager` waits for their threads. Requests
for the same map name run one after the other, and `wait_for_generation(name)` waits for them: the loading
screen uses it so that "Next" never opens an old file while the map prepared in advance is being written.


## Parameters per difficulty (`Map_gen.get_difficulty_config`)

Size = random value in `[min_size, max_size]` for width and for height, picked again for every attempt.

| Diff. | Side min–max | min_moves–max_moves |
|---|---|---|
| 1 | 18–23 | 11–18 |
| 2 | 26–31 | 16–23 |
| 3 | 34–39 | 21–28 |
| 4 | 42–47 | 26–33 |
| 5 | 50–55 | 31–38 |

Formulas: `min_size = 10 + 8d`, `max_size = 15 + 8d`, `min_moves = 5d + 6`, `max_moves = 5(d+1) + 8`.


## Building a single map (`MapGeneration.generate_single_map`)

On a `w × h` grid (wall border, ice inside), in order:

1. **Entrance** `I` at a random position; **exit** `E` chosen as the farthest (Euclidean) of 5 candidates.
2. **Ground** `T`: `w·h / (15 + 5d)` cells.
3. **Obstacles**: `5d + w·h/25` square wall blocks of 1×1…3×3.
4. **Scattered walls**: `w·h / 8` single-wall attempts.
5. **Fragile ice** `D` (d ≥ 2): `3(d−1) + w·h/80`.
6. **Conveyors** `1–4` (d ≥ 3): `2d + w·h/120`, random direction among those not pointing at a wall.
7. **Holes** `B` (d ≥ 4): `2(d−2) + w·h/100`.

Special tiles are placed only on `G` cells other than entrance/exit (50–100 attempts each).


## Solvability and minimum moves (`MapPathfinding` + `MapTerrain`)

- Search state: `(x, y, last_direction, broken_ice_set)`; `last_direction = 4` is the initial state.
- Transitions are the 4 moves, fully simulated by `MapTerrain.simulate_move` (slide, chained conveyors
  with loop detection, fragile ice breaking at the end). Moves that don't move the player, that end on
  `B`/`X` or on already broken ice are discarded.
- **Cost**: 1 if the direction changes (or it is the first move), **0 if the same direction is repeated**.
  So `min_moves` counts *direction changes*, not actual moves (`total_moves` = sequence length).
- The search (`run_search`) is a **0-1 BFS**: states are processed one cost level at a time (0-cost
  moves are appended to the current level, 1-cost moves to the next one), so the first time the exit
  is taken out of a level its cost is minimal. It gives up (`min_moves = -1`) once the level cost
  exceeds `max_moves`. The path is rebuilt from the `parent` pointers of the exit state.
- Distances are indexed only by `(x, y, dir)`, not by the broken-ice state: each state keeps the
  broken ice of the first path that reached it with its final cost and later moves are simulated
  with it, so the returned path is always really playable and costs exactly `min_moves`. On maps with
  fragile ice a cheaper path that needs a *different* broken-ice state can be missed (G2 in
  [09_Known_Issues.md](09_Known_Issues.md)); without fragile ice the result is exact.
- Tests: `tests/test_pathfinding.gd` (hand-made maps with a known optimum, and 150 random maps
  checked against an independent exact reference and by replaying the returned path).


## Online maps (dedicated server)

`MapManager.get_online_map(user1, user2, difficulty, target_moves)` returns `{grid, name, id}`:

1. `GameAPI.get_uncompleted_map()` → `/api/v1/maps/uncompleted`: a stored map of that difficulty that neither player has
   completed.
2. Only if there is none, `create_new_map()` generates one while the players wait (logged as a warning) and stores it
   with `/api/v1/maps/new`. If the API is down the map is played anyway, with id -1, and its completion is not saved.
3. `fill_reserve()` starts in the background.

**Reserve**: for each difficulty, `RESERVE_SIZE` (10) maps that nobody has completed. Such a map is new for any pair of
players, so nobody waits while the reserve is not empty. The server fills it at startup and after each match starts, one
map at a time on one thread; at the first failure it stops until the next match. Filling it from empty takes about
20 s on the development PC (medians per map: 0.2 s at difficulty 3, 0.5 s at 4, 1.1 s at 5, at most 3.7 s).

**Order**: in Career `LevelManager.get_target_moves()` grows from the lowest to the highest `min_moves` of the difficulty
with the levels completed (over 20 levels at difficulty 5), and the API picks at random among the 5 maps closest to it:
two players do not get the same sequence. In Ranked any uncompleted map of difficulty 4–5 can come out.

Test: `tests/integration/run_map_reserve_validation.gd` (backend simulated).


## Play with a friend

The host generates the maps on its device, without the API. The next one is prepared during the match
(`ServerManager._prepare_next_friends_map`, kept in `Room.next_map`): the next level comes only after a win, so its
difficulty is already known.


## Offline generation (Training)

Double buffering with two fixed names (`generated_map1` / `generated_map2`):
- `LoadingScreen` generates (or loads) the map to play;
- as soon as the level starts, `LevelOffline.finalize_level_setup()` generates the other map in the background;
- "Next level" switches to the other name, "Retry" (`has_retried`) replays the current one.
