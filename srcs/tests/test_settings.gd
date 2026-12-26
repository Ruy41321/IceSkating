extends RefCounted
# Settings: saved in their own section of the settings file (other sections kept), read back after a
# restart, bad values fall back to the defaults, and the game reads them (frame cap, swipe distance,
# theme, particles, high-contrast markers, pause button). Run through tests/run_tests.gd.

const FILE := "user://test_settings.cfg"

var failures := 0


func run() -> int:
	var tree: SceneTree = Engine.get_main_loop()
	var real_path: String = Settings.path
	var real_values: Dictionary = Settings._values.duplicate()
	DirAccess.remove_absolute(FILE)
	var other := ConfigFile.new()
	other.set_value("localization", "language", "de")
	other.save(FILE)
	Settings.path = FILE
	Settings.load_settings()
	check(Settings._values == Settings.DEFAULTS, "defaults without a saved value")

	Settings.set_value("fps_limit", 30)
	check(Engine.max_fps == 30, "frame cap applied at once")
	Settings.set_value("theme", "midnight")
	check(ArtPalette.current_theme() == "midnight", "theme picked in the settings wins over the clock")
	Settings.set_value("text_size", 2)
	check(Settings.font_size(20) == roundi(20 * Settings.TEXT_SCALES[2]), "text size scales fonts")
	Settings.set_value("swipe_sensitivity", 0)
	Settings.set_value("particles", false)
	Settings.set_value("high_contrast", true)
	Settings.set_value("show_pause_button", false)
	Settings.set_value("vibration", false)
	Settings.set_value("theme", "summer")  # Not a theme: refused
	check(Settings.get_value("theme") == "auto", "invalid value falls back to the default")

	var saved := ConfigFile.new()
	saved.load(FILE)
	check(saved.get_value("localization", "language", "") == "de", "other sections are kept")
	Settings._values = Settings.DEFAULTS.duplicate()  # "Restart"
	Settings.load_settings()
	check(Settings.get_value("fps_limit") == 30 and Settings.get_value("swipe_sensitivity") == 0 and not Settings.particles_enabled()
		and Settings.get_value("high_contrast") and not Settings.get_value("show_pause_button") and Settings.get_value("text_size") == 2,
		"values survive a restart")
	saved.set_value(Settings.SECTION, "fps_limit", "fast")
	saved.save(FILE)
	Settings.load_settings()
	check(Settings.get_value("fps_limit") == 60, "a hand-edited wrong type falls back to the default")

	# The level renderer and the player follow them
	var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	tilemap.build(["MMMMMM", "MIGDBM", "MG12EM", "MMMMMM"])
	check(tilemap.markers != null and tilemap.markers.grid[1] == "MIGDBM", "high contrast: markers over the special tiles")
	check(not tilemap.get_node("Snow").visible, "particles off: no snow")
	tilemap.break_ice(Vector2i(3, 1))
	check(tilemap.markers.grid[1] == "MIGBBM" and tilemap.get_child_count() == 6, "broken ice: hole marker, no shards")  # CaveFloor, Shadows, Walls, Snow, Overlay, Markers
	tilemap.free()
	var player: PlayerBase = load(GlobalVariables.player_offline_path).instantiate()
	tree.root.add_child(player)
	var press := InputEventScreenTouch.new()
	press.pressed = true
	GlobalVariables.last_option_panel_close_time = -10.0  # No menu was just closed
	player.handle_touch_input(press)
	check(player.min_swipe_distance == Settings.SWIPE_DISTANCES[0], "swipe distance from the settings")
	player.free()
	var panel: OptionPanel = load("res://scene/panels/optionPanel/OptionPanel.tscn").instantiate()
	tree.root.add_child(panel)
	await tree.process_frame
	check(not panel._pause_button.visible and panel._hud.visible, "pause button hidden, HUD still shown")
	panel.free()

	DirAccess.remove_absolute(FILE)
	Settings.path = real_path
	Settings._values = real_values
	Settings.apply()
	return failures


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)
