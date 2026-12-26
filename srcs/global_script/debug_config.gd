# Debug Configuration
# This file allows you to quickly configure debug settings for development

extends Resource
class_name DebugConfig

#region DEBUG PRESETS

# Quick preset configurations
enum DebugPreset {
	RELEASE,        # Only errors and warnings (exported release builds)
	RELEASE_SERVER, # The same, plus the server's start, rooms and map reserve (exported dedicated server)
	DEVELOPMENT,    # Common development debugging
	FULL_DEBUG,     # Everything enabled for deep debugging
	HEADLESS_SERVER, # Optimized for headless server debugging
	CUSTOM          # Use custom settings below
}

#endregion

#region DEBUG LEVELS (matching DebugManager.Level)

enum Level {
	NONE = 0,      # No debug output
	ERROR = 1,     # Only critical errors
	WARNING = 2,   # Errors and warnings
	INFO = 3,      # General information
	DEBUG = 4,     # Detailed debugging info
	VERBOSE = 5    # Everything including detailed traces
}

#endregion

#region CONFIGURATION

# Preset of the development runs (editor, command line, debug exports): choose it here. Release exports always use
# RELEASE or RELEASE_SERVER, see current_preset()
const CURRENT_PRESET: DebugPreset = DebugPreset.CUSTOM

# Custom settings (used when CURRENT_PRESET is CUSTOM)
const CUSTOM_DEBUG_LEVEL = Level.DEBUG
const CUSTOM_CATEGORIES = {
	"PLAYER_INPUT": true,       # Player input and movement
	"MENU": false,               # Menu and UI interactions
	"NETWORK": true,             # Multiplayer networking
	"MAP_GENERATION": true,     # Map loading and generation
	"MAP_MANAGEMENT": false,     # Map management and operations
	"GAME_STATE": true,          # Game state changes
	"ANIMATION": true,           # Animation system
	"LEVEL_MANAGEMENT": false,   # Level transitions
	"AUTHENTICATION": true,      # User authentication
	"ROOM_MANAGEMENT": true,     # Room creation/joining
	"RANKED_SYSTEM": true,       # Ranked mode system
	"PLAYER_MANAGEMENT": false,  # Player spawning and management
	"GENERAL": true,             # General debug messages
	"AUDIO": true,               # Audio system messages
	"SERVER": true               # Dedicated server: start and map reserve
}

#endregion

#region PRESET DEFINITIONS

static func current_preset(is_release: bool, is_dedicated_server: bool) -> DebugPreset:
	if is_release:
		return DebugPreset.RELEASE_SERVER if is_dedicated_server else DebugPreset.RELEASE
	return DebugPreset.HEADLESS_SERVER if is_dedicated_server else CURRENT_PRESET

static func get_preset_settings(preset: DebugPreset) -> Dictionary:
	"""Get debug settings for a given preset. Errors and warnings ignore the categories"""
	match preset:
		DebugPreset.RELEASE:
			return {
				"level": Level.WARNING,
				"categories": {}
			}
		
		DebugPreset.RELEASE_SERVER:
			return {
				"level": Level.INFO,
				"categories": {"SERVER": true, "ROOM_MANAGEMENT": true}
			}
		
		DebugPreset.DEVELOPMENT:
			return {
				"level": Level.DEBUG,
				"categories": {
					"GENERAL": true,
					"PLAYER_INPUT": true,
					"MENU": true,
					"NETWORK": false,
					"MAP_GENERATION": true,
					"MAP_MANAGEMENT": true,
					"GAME_STATE": true,
					"ANIMATION": false,
					"LEVEL_MANAGEMENT": true,
					"AUTHENTICATION": false,
					"ROOM_MANAGEMENT": false,
					"RANKED_SYSTEM": true,
					"PLAYER_MANAGEMENT": true,
					"AUDIO": true,
					"SERVER": true
				}
			}
		
		DebugPreset.FULL_DEBUG:
			return {
				"level": Level.VERBOSE,
				"categories": {
					"GENERAL": true,
					"PLAYER_INPUT": true,
					"MENU": true,
					"NETWORK": true,
					"MAP_GENERATION": true,
					"MAP_MANAGEMENT": true,
					"GAME_STATE": true,
					"ANIMATION": true,
					"LEVEL_MANAGEMENT": true,
					"AUTHENTICATION": true,
					"ROOM_MANAGEMENT": true,
					"RANKED_SYSTEM": true,
					"PLAYER_MANAGEMENT": true,
					"AUDIO": true,
					"SERVER": true
				}
			}
		
		DebugPreset.HEADLESS_SERVER:
			return {
				"level": Level.DEBUG,
				"categories": {
					"GENERAL": true,
					"PLAYER_INPUT": false,
					"MENU": false,
					"NETWORK": true,
					"MAP_GENERATION": true,
					"MAP_MANAGEMENT": true,
					"GAME_STATE": true,
					"ANIMATION": false,
					"LEVEL_MANAGEMENT": true,
					"AUTHENTICATION": true,
					"ROOM_MANAGEMENT": true,
					"RANKED_SYSTEM": true,
					"PLAYER_MANAGEMENT": true,
					"AUDIO": false,
					"SERVER": true
				}
			}
		
		DebugPreset.CUSTOM:
			return {
				"level": CUSTOM_DEBUG_LEVEL,
				"categories": CUSTOM_CATEGORIES
			}
		
		_:
			return get_preset_settings(DebugPreset.DEVELOPMENT)

#endregion
