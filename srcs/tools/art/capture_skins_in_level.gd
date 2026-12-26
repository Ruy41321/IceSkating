extends Node
## Renders every player skin at its real size in a real (seeded) generated level with the real camera: one overview per
## theme and screen, one row per skin, both styles standing and moving. "phone" is drawn at 648 lines and scaled up to
## 1080 as the game does, "computer" is drawn at 1080 lines. Also saves one whole screen for each.
## Needs a real window, so do not pass --headless. From the repository root:
##   godot --path srcs --resolution 640x360
##       res://tools/art/CaptureSkinsInLevel.tscn -- <output dir>

const SCREENS := {
	"phone": [Vector2i(1152, 648), Window.CONTENT_SCALE_MODE_VIEWPORT],
	"computer": [Vector2i(1920, 1080), Window.CONTENT_SCALE_MODE_CANVAS_ITEMS],
}
const LINES := 1080
const POSES := ["idle_front", "walk_front", "walk_right", "walk_back"]
const CROP := Vector2i(120, 108)  # Pixels at 1080 lines around the player
const MAP_SEED := 7

var out_dir: String


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else OS.get_user_data_dir()
	Settings.path = "user://capture_skins_in_level.cfg"  # The camera saves its zoom: leave the real settings alone
	LevelManager.play_always_with_main_map = true  # No background map generation
	Settings._values.level_intro = false
	Settings._values.camera_zoom = 1.0
	for theme in ArtPalette.PALETTES:
		for screen in SCREENS:
			await _capture(theme, screen)
	ArtPalette.theme_override = ""
	get_tree().quit()


func _capture(theme: String, screen: String) -> void:
	ArtPalette.theme_override = theme
	get_window().size = SCREENS[screen][0]
	get_window().content_scale_mode = SCREENS[screen][1]
	seed(MAP_SEED)
	var rows := []
	for row in MapGeneration.generate_single_map(18, 18, 1, [0, 0, 0, 0]):
		rows.append("".join(row))
	MapManager.set_map_grid(rows)
	var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	LevelManager.player_spawn_position = tilemap.build(rows)
	LevelManager.tilemap = tilemap
	await get_tree().process_frame
	var level: Node = load(GlobalVariables.level_offline_path).instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	await get_tree().create_timer(1.0).timeout
	var player: PlayerBase = level.find_children("*", "PlayerBase", true, false)[0]
	player.set_physics_process(false)  # The poses are set here
	player.position = tilemap.map_to_local(_free_cell(rows))
	await get_tree().create_timer(1.0).timeout  # The camera follows

	var columns := POSES.size() * 2  # Two styles
	var overview := Image.create(columns * CROP.x, PlayerSkins.SKINS.size() * CROP.y, false, Image.FORMAT_RGBA8)
	for row in PlayerSkins.SKINS.size():
		for column in columns:
			player.set_skin(PlayerSkins.SKINS[row], 1 + column / POSES.size())
			player.animation_player.play("RESET")
			player.animation_player.advance(0)
			player.animation_player.play(POSES[column % POSES.size()])
			player.animation_player.advance(0)
			player.animation_player.pause()
			var image := await _screenshot()
			var center := Vector2i(player.get_global_transform_with_canvas().origin * LINES / get_viewport().get_visible_rect().size.y)
			overview.blit_rect(image, Rect2i(center - CROP / 2 - Vector2i(0, 4), CROP), Vector2i(column, row) * CROP)
			if row == 0 and column == 0:
				image.save_png(out_dir.path_join("level_%s_%s.png" % [theme, screen]))
	overview.save_png(out_dir.path_join("skins_%s_%s.png" % [theme, screen]))
	print("Saved skins_%s_%s.png" % [theme, screen])
	get_tree().current_scene = self
	level.queue_free()
	await get_tree().process_frame


func _screenshot() -> Image:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	if image.get_height() != LINES:
		image.resize(image.get_width() * LINES / image.get_height(), LINES, Image.INTERPOLATE_BILINEAR)
	return image


func _free_cell(rows: Array) -> Vector2i:
	"""Ice with a wall above, near the middle of the map"""
	var best := Vector2i(1, 1)
	var middle := Vector2(rows[0].length(), rows.size()) / 2
	for y in range(1, rows.size() - 1):
		for x in range(1, rows[y].length() - 1):
			if rows[y].substr(x - 1, 3) == "GGG" and rows[y - 1][x] == "M" and Vector2(x, y).distance_to(middle) < Vector2(best).distance_to(middle):
				best = Vector2i(x, y)
	return best
