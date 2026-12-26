extends Node

#region SERVER ENDPOINTS

# The production backend URL is not hard-coded: clients get it from the service registry
# (ServiceRegistry autoload). The game server is reached at wss://<api host>/ws.
# Plain local game server used when LevelManager.use_local_server is true (development only)
const LOCAL_WEBSOCKET_URL = "ws://localhost:7001"

#endregion

#region SCENE PATHS

var loading_screen_path: String = "res://scene/loadingScreen/LoadingScreen.tscn"
var tilemap_path: String = "res://scene/levels/tileMap/BaseTileMap.tscn"
var level_offline_path: String = "res://scene/levels/levelOffline/LevelOffline.tscn"
var level_online_path: String = "res://scene/levels/levelOnline/LevelOnline.tscn"
var start_menu_path: String = "res://scene/startMenu/StartMenu.tscn"
var player_online_path: String = "res://scene/player/playerOnline/PlayerOnline.tscn"
var player_offline_path: String = "res://scene/player/playerOffline/PlayerOffline.tscn"

#endregion

#region TILE MAPPING CONFIGURATION

# Character to atlas coordinates mapping (atlases painted by tools/art/tile_painter.gd).
# Walls (M) are drawn by LevelTileMap on their own layer with a variant chosen from their wall
# neighbours; the entry below is the isolated-wall variant.
var tile_mapping = {
	"M": Vector2i(0, 0), # Wall
	"G": Vector2i(0, 0), # Ice
	"D": Vector2i(1, 0), # Damaged ice
	"T": Vector2i(2, 0), # Terrain
	"I": Vector2i(3, 0), # Player spawn
	"E": Vector2i(0, 1), # Exit
	"B": Vector2i(1, 1), # Hole in ice
	"1": Vector2i(2, 1), # Arrow right
	"2": Vector2i(3, 1), # Arrow left
	"3": Vector2i(0, 2), # Arrow down
	"4": Vector2i(1, 2), # Arrow up
}

# Character to tileset source mapping (0 = floor_tiles.png, 1 = wall_tiles.png)
var tile_id_mapping = {
	"M": 1, # Wall
	"G": 0, # Ice
	"D": 0, # Damaged ice
	"T": 0, # Terrain
	"I": 0, # Player spawn
	"E": 0, # Exit
	"B": 0, # Hole in ice
	"1": 0, # Arrow right
	"2": 0, # Arrow left
	"3": 0, # Arrow down
	"4": 0, # Arrow up
}

#endregion

#region STATE FLAGS

var map_gen_error: bool = false  # Flag for map generation errors
var is_option_panel_open: bool = false  # Flag to track if option panel is open
var last_option_panel_close_time: float = 0.0  # Timestamp when option panel was last closed

#endregion

#region ERROR FLAGS

#endregion

#region GAME STATE FLAGS

var exit_message_key: String = ""  # Localization key of a message for the start menu after leaving a match (e.g. partner disconnected)

#endregion

#region DEBUG HELPER FUNCTIONS

# Quick debug functions that can be used in any script
# These functions automatically reference the DebugManager autoload

func d_error(message: String, category: String = "GENERAL") -> void:
	"""Quick error debug function"""
	DebugManager.error(message, category)

func d_warning(message: String, category: String = "GENERAL") -> void:
	"""Quick warning debug function"""
	DebugManager.warning(message, category)

func d_info(message: String, category: String = "GENERAL") -> void:
	"""Quick info debug function"""
	DebugManager.info(message, category)

func d_debug(message: String, category: String = "GENERAL") -> void:
	"""Quick debug function"""
	DebugManager.debug(message, category)

func d_verbose(message: String, category: String = "GENERAL") -> void:
	"""Quick verbose debug function"""
	DebugManager.verbose(message, category)

# Category-specific helper functions for common debug scenarios
func d_player_input(message: String) -> void:
	"""Debug player input events"""
	d_debug(message, "PLAYER_INPUT")

func d_menu(message: String) -> void:
	"""Debug menu interactions"""
	d_debug(message, "MENU")

func d_network(message: String) -> void:
	"""Debug network events"""
	d_debug(message, "NETWORK")

func d_map_gen(message: String) -> void:
	"""Debug map generation"""
	d_debug(message, "MAP_GENERATION")

func d_game_state(message: String) -> void:
	"""Debug game state changes"""
	d_debug(message, "GAME_STATE")

func d_level_mgmt(message: String) -> void:
	"""Debug level management"""
	d_debug(message, "LEVEL_MANAGEMENT")

#endregion
