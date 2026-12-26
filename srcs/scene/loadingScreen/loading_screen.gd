extends Control
## Shown while a Training map is generated (on a thread) before LevelOffline: the game's logo,
## the player's skater gliding on a strip of ice and a gameplay tip, in the lobby style and colours of the
## current theme, over the ice cave. Built in code.

const TIPS := ["lobby_hint_slide", "lobby_hint_snow", "lobby_hint_belt", "lobby_hint_fragile", "lobby_hint_hole", "info_tip", "info_camera_text"]
const LOGO := preload("res://assets/logo/windows/logo_nobg.png")
const BACKGROUND := "res://assets/backgrounds/loading_%s.png"  # %s = theme name
const TRACK_WIDTH := 360.0
const SKATER_SIZE := 72.0

var tip_key: String = TIPS.pick_random()  # Set before _ready to force a tip (screenshot tool)
var preview := false  # Screenshot tool: only the look, no map loading

func _ready() -> void:
	GlobalVariables.d_info("Loading screen started...", "LEVEL_MANAGEMENT")
	_build()
	if not preview:
		await process_map_loading()

func _build() -> void:
	var colors := LobbyStyle.colors(ArtPalette.current_theme())
	theme = LobbyStyle.make_theme(colors)
	var background := TextureRect.new()
	background.texture = load(BACKGROUND % ArtPalette.current_theme())
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 560
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 18)
	center.add_child(column)

	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(title_row)
	title_row.add_child(LobbyStyle.picture(LOGO, 64))
	title_row.add_child(LobbyStyle.wordmark(440))

	var status := Label.new()
	status.text = LocalizationManager.get_text("loading_title")
	status.theme_type_variation = "AccentLabel"
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(status)
	column.add_child(_build_track(colors))

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", LobbyStyle.box(Color(colors.raised, 0.6), 16, 20, 14, colors.border, 1))
	column.add_child(card)
	var tip := VBoxContainer.new()
	tip.add_theme_constant_override("separation", 4)
	card.add_child(tip)
	var tip_title := Label.new()
	tip_title.text = LocalizationManager.get_text("loading_tip")
	tip_title.theme_type_variation = "AccentLabel"
	tip.add_child(tip_title)
	var tip_text := Label.new()
	tip_text.text = LocalizationManager.get_text(tip_key)
	tip_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_child(tip_text)

	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)

func _build_track(colors: Dictionary) -> Control:
	"""A strip of ice with the player's skater sliding back and forth on it"""
	var track := Control.new()
	track.custom_minimum_size = Vector2(TRACK_WIDTH, SKATER_SIZE + 6)
	track.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var ice := ColorRect.new()
	ice.color = Color(colors.ice, 0.55)
	ice.size = Vector2(TRACK_WIDTH, 6)
	ice.position = Vector2(0, SKATER_SIZE - 4)
	track.add_child(ice)
	var skater := TextureRect.new()
	skater.texture = SkinMenu.preview(PlayerSkins.selected())
	skater.texture_filter = PlayerSkins.TEXTURE_FILTER
	skater.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	skater.size = Vector2(SKATER_SIZE, SKATER_SIZE)
	track.add_child(skater)
	var slide := create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	slide.tween_property(skater, "position:x", TRACK_WIDTH - SKATER_SIZE, 1.1).from(0.0)
	slide.tween_property(skater, "position:x", 0.0, 1.1)
	return track

func process_map_loading() -> void:
	"""Process map loading and scene transition"""
	var difficulty: String = LevelManager.get_offline_difficulty()
	var map_name = LevelManager.get_to_play_map_name()
	
	GlobalVariables.d_debug("Processing map: " + map_name + " with difficulty: " + str(difficulty), "MAP_GENERATION")
	
	var file_path: String = await determine_map_file_path(map_name, difficulty)
	
	if file_path.is_empty():
		GlobalVariables.d_error("Error: Failed to determine map file path", "MAP_GENERATION")
		GlobalVariables.map_gen_error = true
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.start_menu_path)
		return
	
	var map_data = MapManager.get_map_data(file_path)
	if map_data == null:
		GlobalVariables.map_gen_error = true
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.start_menu_path)
		return
	
	var grid = map_data.get("grid", [])
	if grid.is_empty():
		GlobalVariables.map_gen_error = true
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.start_menu_path)
		return
	
	MapManager.set_map_grid(grid)
	
	if not ResourceLoader.exists(GlobalVariables.tilemap_path):
		GlobalVariables.map_gen_error = true
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.start_menu_path)
		return
	
	var tilemap_resource = load(GlobalVariables.tilemap_path)
	if tilemap_resource == null:
		GlobalVariables.map_gen_error = true
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.start_menu_path)
		return
	
	var tilemap := tilemap_resource.instantiate() as LevelTileMap
	if tilemap == null:
		GlobalVariables.map_gen_error = true
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.start_menu_path)
		return
	
	LevelManager.player_spawn_position = tilemap.build(MapManager.get_map_grid())
	LevelManager.tilemap = tilemap

	# Use call_deferred to ensure proper scene transition
	get_tree().call_deferred("change_scene_to_file", GlobalVariables.level_offline_path)

func determine_map_file_path(map_name: String, difficulty: String) -> String:
	"""Determine the file path for the map based on configuration"""
	if LevelManager.new_map:
		LevelManager.new_map = false  # Reset for next time
		return await handle_new_map_generation(map_name, difficulty)
	else:
		return await handle_existing_or_generate_map(map_name, difficulty)

func handle_new_map_generation(map_name: String, difficulty: String) -> String:
	"""Generate a new map, overwriting if it exists"""
	await MapManager.generate_map_threaded(map_name, difficulty)
	return "user://maps/" + map_name + ".map"

func handle_existing_or_generate_map(map_name: String, difficulty: String) -> String:
	"""Check if map exists, otherwise generate it"""
	var user_map_path = "user://maps/" + map_name + ".map"
	
	# The map generated in advance may not be ready yet: a file already there would be an older map
	await MapManager.wait_for_generation(map_name)
	
	if FileAccess.file_exists(user_map_path):
		GlobalVariables.d_debug("Map '" + map_name + "' found in user://maps/, loading directly...", "MAP_GENERATION")
		return user_map_path
	else:
		GlobalVariables.d_info("Map '" + map_name + "' not found, generating...", "MAP_GENERATION")
		await MapManager.generate_map_threaded(map_name, difficulty)
		return user_map_path
