# Debug system: quick guide

Every log goes through one system, so messages can be filtered without removing them from the code. The full
reference is `DEBUG_SYSTEM.md`.

## Writing a message

```gdscript
# From the most to the least important; the second argument is the category
GlobalVariables.d_error("Cannot open the map file", "MAP_GENERATION")   # Something is broken
GlobalVariables.d_warning("Peer already authenticated", "NETWORK")      # Possible problem
GlobalVariables.d_info("Room created: " + room_id, "ROOM_MANAGEMENT")   # Important event
GlobalVariables.d_debug("New position: " + str(position), "PLAYER_INPUT")
GlobalVariables.d_verbose("Every detail", "PLAYER_INPUT")

# Shortcuts for d_debug with the most common categories
GlobalVariables.d_player_input("Player movement")
GlobalVariables.d_menu("Menu interaction")
GlobalVariables.d_network("Network event")
GlobalVariables.d_map_gen("Map generation")
GlobalVariables.d_game_state("Game state change")
GlobalVariables.d_level_mgmt("Level management")
```

## Choosing what is printed

Development runs use the preset in `global_script/debug_config.gd`:

```gdscript
const CURRENT_PRESET: DebugPreset = DebugPreset.CUSTOM
```

| Preset | When to use it |
|--------|----------------|
| `RELEASE` | Errors and warnings only. Release exports always use it |
| `RELEASE_SERVER` | The same, plus the server's start, rooms and map reserve. The exported dedicated server always uses it |
| `DEVELOPMENT` | Normal development |
| `FULL_DEBUG` | Everything |
| `HEADLESS_SERVER` | Dedicated server in development runs |
| `CUSTOM` | `CUSTOM_DEBUG_LEVEL` and `CUSTOM_CATEGORIES` |

There is nothing to change before a release.

## Rules

1. Do not use `print()`: use the function of the right level, with a category.
2. Do not remove useful messages: filter them.
3. In code that runs every frame, check `DebugManager.is_enabled(level, category)` before building the message.
