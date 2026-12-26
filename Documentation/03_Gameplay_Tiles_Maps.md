# 3. Gameplay, tiles and map format

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.


## Movement rules

- The player picks one of 4 directions (keyboard/joypad or swipe ≥ 50 px).
- They move cell by cell **until the next tile stops them**. Input is ignored while moving.
- A new map opens on the exit and the camera flies to the player; the player chooses the zoom, and explores
  the map without moving with the camera button or two fingers / right mouse button (chapter 7, "Camera").
- Speed: starts at 150 px/s, accelerates by 300 px/s² up to 400 px/s (tile = 32 px). The server uses the
  same constants to estimate the slide duration (`calc_estimated_time_to_pos`).
- `LevelManager.current_moves_count` counts every started movement, conveyor pushes included.


## Tiles

| Char | Name | Behaviour when entered |
|---|---|---|
| `M` | Wall | Blocks: the player stops on the **previous** cell (`wall_stop` sound) |
| `G` | Ice | Keep sliding |
| `T` | Ground | Stop **on** it |
| `I` | Entrance/spawn | Stop on it; player start position |
| `E` | Exit | Stop on it → win |
| `D` | Fragile ice | Slide; when the move ends every `D` crossed becomes `B`. If the player stops on a `D` it stays intact until they leave it |
| `B` | Hole | Stop on it → fall (`PlayerFinale`) → loss |
| `1` `2` `3` `4` | Conveyor → ← ↓ ↑ | Stop on it, then a new move starts automatically in the conveyor direction |
| `X` | Broken ice | Internal to the generator only (same as `B`), never written to files |

### Conveyor belts: how they actually work

On the client (`PlayerBase.handle_special_tiles` → `handle_conveyor_belt`), when the player stops on a
conveyor an `InputEventAction` (`belt_right`, ...) is injected. `_input` accepts it even when the player
otherwise couldn't move (`is_belt_push`) and treats it as a normal move. Online, the injected move is sent
to the server like any other input, and only by the local player. The server enforces it: on a conveyor whose
way is free any requested direction becomes the conveyor's one, and a player still there after
`ServerManager.CONVEYOR_PUSH_DELAY` (2 s) is moved by the server.

### Co-op (2 players)

- Players block each other: whoever slides into the other stops on the previous cell.
- If the other player moves away while the first one is stopped against them, the movement resumes
  (`direction_when_going_on_player` on the client, `direction_when_colliding_player` on the server).
- **Win** if *at least one* player reaches `E`. **Loss** only if *every* player fell into a hole.
  A player who fell is out of the match (`PlayerState.WAITING`) and the camera switches to the partner.

### Ranked

- Random difficulty 4 or 5.
- 1 bonus life per level (`starting_bonus_life_amount = 1`): losing and retrying while the life is
  available does not reset the streak. Replaying a map already won costs nothing and does not grow the streak.
- The best streak becomes `best_score` in the DB.

### Career

- Difficulty depends on `maps_completed` (the maximum among the room's players):

| Maps completed | Difficulty |
|---|---|
| 0–1 | 1 |
| 2–4 | 2 |
| 5–9 | 3 |
| 10–19 | 4 |
| 20+ | 5 |

(`LevelManager.DIFFICULTY_THRESHOLDS`)

### Training

| Choice | Generated difficulty |
|---|---|
| easy | 1 or 2 |
| medium | 3 or 4 |
| hard | 5 |


## `.map` file format

Plain text, one line per grid row. Example (header written by `MapIO`; files from before 2026-12-24 have it in Italian and still open):

```
# Map generated with difficulty: 3
# Terrain: M=Wall, G=Ice, T=Ground, I=Entrance, E=Exit, D=...
# Minimum moves needed (direction changes): 14
# Total moves in the sequence: 14
# Full sequence: RIGHT -> DOWN -> ...
width=37
height=34
difficulty=3
min_moves=14
total_moves=14

MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
MGGGTGGGMGG...
```

Parsing rules (`MapManager.get_map_data`):
- empty lines and lines starting with `#` are ignored;
- lines with `=` before the grid are metadata (`width`, `height`, `difficulty`, `min_moves`, `total_moves`);
- the remaining valid lines are the grid. In memory the grid is an `Array` of `String` (one per row),
  accessed as `grid[y][x]`.

`MapManager.is_valid_map()` checks that a file has a grid, exactly one `I` and at least one `E`.

Paths:
- Offline client: `user://maps/generated_map1.map` and `generated_map2.map` (alternating).
- Server: the grid is in the database (`maps.grid`, rows separated by newlines, without the header); a file
  `user://maps/<thematic_name>.map` exists only while the map is being generated.
- `res://maps/test.map`: bundled map, one of the fallbacks when the generation fails (chapter 4).


## Grid rendering (tileset)

`GlobalVariables.tile_mapping` maps each character to an atlas cell and `tile_id_mapping` to the tileset
source (`0` = floor atlas, `1` = wall atlas). `LevelTileMap.build(grid)` (`scene/levels/tileMap/`) is the
single place that draws a grid, for both Training and online levels: walls go on their own layer with a
variant chosen from their wall neighbours (raised 2.5D look), the map border is made of ordinary walls.
Details, atlases and day/night themes: [chapter 10](10_Art_Style.md).
