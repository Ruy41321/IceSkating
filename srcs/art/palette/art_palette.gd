class_name ArtPalette
extends RefCounted
## Colour palettes of the in-game 2.5D style (see Documentation/10_Art_Style.md).
## Levels use the day theme from DAY_START_HOUR to NIGHT_START_HOUR (device local time), the night
## theme otherwise. tools/art/generate_tiles.gd paints one pair of tile atlases per theme from these
## colours: change a colour, re-run the generator and the game follows.

const DAY_THEME := "glacier"
const NIGHT_THEME := "midnight"
const DAY_START_HOUR := 6
const NIGHT_START_HOUR := 18
const FLOOR_TEXTURE := "res://assets/tileset/floor_tiles_%s.png"  # %s = theme name
const WALL_TEXTURE := "res://assets/tileset/wall_tiles_%s.png"
const CAVE_TEXTURE := "res://assets/tileset/cave_floor.png"  # Same for every theme

const PALETTES := {
	# Day: bright ice, snow ground, ice-block walls, gold accent.
	"glacier": {
		"background": Color("1b2a41"),
		"ice": Color("7cc6ea"), "ice_light": Color("b9e6fa"), "crack": Color("f4fbff"), "crack_shadow": Color("4d93bd"),
		"snow": Color("eef5fa"), "snow_shade": Color("c9dbe8"),
		"wall_top": Color("cfe3f1"), "wall_top_light": Color("f2f9ff"), "wall_edge": Color("4f7aa0"),
		"wall_front": Color("6d9cc4"), "wall_front_dark": Color("3f6890"), "wall_noise": 0.03,
		"metal": Color("6b7486"), "metal_dark": Color("3c4252"), "belt": Color("2e3340"), "chevron": Color("ffc94d"),
		"accent": Color("ffc94d"), "accent_dark": Color("c98a12"), "spawn": Color("4aa3df"),
		"water": Color("1d5f8a"), "water_deep": Color("0b2740"), "rim": Color("f4fbff"),
		"shadow": Color(0.05, 0.12, 0.25, 0.38),
		"cave_dark": Color("2f5680"), "cave_base": Color("44739f"), "cave_light": Color("6a9cc4"), "cave_snow": Color("9cc3de"), "cave_snow_shade": Color("6f9fc5"),
		"cave_far": Color("5b8db8"), "cave_glow_a": Color("ffb850", 0.36), "cave_glow_b": Color("ffd890", 0.32), "vignette": Color("35608c"),
		"cave_rock": Color("c4d8ea"), "cave_crystal": Color("d8f0ff"), "cave_crystal_glow": Color("bfeaff", 0.35),
	},
	# Night: dark rock walls and ground, deep blue ice, cyan accent.
	"midnight": {
		"background": Color("12121c"),
		"ice": Color("2c6e9b"), "ice_light": Color("4fa6d1"), "crack": Color("c8f3ff"), "crack_shadow": Color("173d5a"),
		"snow": Color("454b62"), "snow_shade": Color("363b50"),
		"wall_top": Color("5e6680"), "wall_top_light": Color("8a93ad"), "wall_edge": Color("23263a"),
		"wall_front": Color("363b52"), "wall_front_dark": Color("1f2233"), "wall_noise": 0.08,
		"metal": Color("59606f"), "metal_dark": Color("2b2f3a"), "belt": Color("1e2129"), "chevron": Color("7cf3ff"),
		"accent": Color("7cf3ff"), "accent_dark": Color("1f8fb0"), "spawn": Color("a98bff"),
		"water": Color("0f2c44"), "water_deep": Color("050d17"), "rim": Color("9fdcf5"),
		"shadow": Color(0.0, 0.0, 0.05, 0.5),
		"cave_dark": Color("0f1422"), "cave_base": Color("1b2338"), "cave_light": Color("2c3a57"), "cave_snow": Color("46536f"), "cave_snow_shade": Color("303c56"),
		"cave_far": Color("12121c"), "cave_glow_a": Color("4fe0b8", 0.28), "cave_glow_b": Color("8a6cff", 0.28), "vignette": Color("12121c"),
		"cave_rock": Color("4c587c"), "cave_crystal": Color("6fc3dc"), "cave_crystal_glow": Color("35c8e6", 0.4),
	},
}


static func get_palette(theme: String) -> Dictionary:
	return PALETTES[theme]


static func theme_for_hour(hour: int) -> String:
	return DAY_THEME if hour >= DAY_START_HOUR and hour < NIGHT_START_HOUR else NIGHT_THEME


static var theme_override := ""  # Screenshot tools force a theme with this; "" = follow the clock


static func current_theme() -> String:
	"""theme_override when set, else the theme picked in the settings, else the one for the local time"""
	if theme_override != "":
		return theme_override
	var tree := Engine.get_main_loop() as SceneTree
	var settings: Node = tree.root.get_node_or_null("Settings") if tree else null
	if settings and settings.theme_choice() != "":
		return settings.theme_choice()
	return theme_for_hour(Time.get_datetime_dict_from_system().hour)
