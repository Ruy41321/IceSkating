extends Node
## Renders the area outside the level with real (seeded) generated maps and the real level camera: a small, a medium
## and a large map, zoomed out as far as the camera goes ("out") and at the normal zoom ("play"), in both themes,
## desktop (16:9) and phone (20:9). Also writes one overview per theme: one row per window size.
## Needs a real window, so do not pass --headless. From the repository root:
##   godot --path srcs --resolution 640x360
##       res://tools/art/CaptureOutside.tscn -- <output dir> [glacier,midnight] [small_play,small_out,...]
## HD=1 renders the same view with 5/3 of the pixels: 1920x1080 for desktop.
## CONTRAST=1 turns on the high-contrast tiles, PARTICLES=0 turns off the particles.

const SIZES := {"desktop": Vector2i(1152, 648), "phone": Vector2i(1440, 648)}
const MAPS := {"small": [18, 18, 1], "medium": [38, 34, 3], "large": [55, 50, 5]}  # Width, height, difficulty
const SHOTS := ["small_play", "small_out", "medium_out", "large_out"]
const MAP_SEED := 7
const OVERVIEW_SCALE := 0.5

var out_dir: String
var scale := 5.0 / 3.0 if OS.get_environment("HD") == "1" else 1.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else OS.get_user_data_dir()
	var themes: Array = args[1].split(",") if args.size() > 1 else ArtPalette.PALETTES.keys()
	var shots: Array = args[2].split(",") if args.size() > 2 else SHOTS
	Settings.path = "user://capture_outside.cfg"  # The camera saves its zoom: leave the real settings alone
	LevelManager.play_always_with_main_map = true  # No background map generation
	Settings._values.level_intro = false
	Settings._values.high_contrast = OS.get_environment("CONTRAST") == "1"
	Settings._values.particles = OS.get_environment("PARTICLES") != "0"
	for theme in themes:
		var images: Array[Image] = []
		for size_name in SIZES:
			for shot in shots:
				images.append(await _capture(theme, size_name, shot))
		_save_overview(theme, images, shots.size())
	ArtPalette.theme_override = ""
	get_tree().quit()


func _capture(theme: String, size_name: String, shot: String) -> Image:
	ArtPalette.theme_override = theme
	MapManager.set_map_grid(_generate_map(MAPS[shot.get_slice("_", 0)]))
	var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	LevelManager.player_spawn_position = tilemap.build(MapManager.get_map_grid())
	LevelManager.tilemap = tilemap
	get_window().borderless = true  # With a title bar Windows makes it smaller than the screen
	get_window().size = SIZES[size_name] * scale
	await get_tree().process_frame
	Settings._values.camera_zoom = 0.01 if shot.ends_with("out") else 1.0  # The camera stops at the whole map
	var level: Node = load(GlobalVariables.level_offline_path).instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	await get_tree().create_timer(1.2).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := out_dir.path_join("%s_%s_%s.png" % [theme, size_name, shot])
	image.save_png(path)
	print("Saved %s (%d draw calls)" % [path, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	get_tree().current_scene = self
	level.queue_free()
	await get_tree().process_frame
	return image


func _generate_map(config: Array) -> Array:
	"""A map as the game generates it, the same at every run (it may have no solution: it is only looked at)"""
	seed(MAP_SEED)
	var rows := []
	for row in MapGeneration.generate_single_map(config[0], config[1], config[2], [0, 0, 0, 0]):
		rows.append("".join(row))
	return rows


func _save_overview(theme: String, images: Array[Image], columns: int) -> void:
	var gap := 8
	var cell := Vector2i(Vector2(SIZES.phone) * scale * OVERVIEW_SCALE)
	var rows := images.size() / columns
	var overview := Image.create(columns * (cell.x + gap) + gap, rows * (cell.y + gap) + gap, false, Image.FORMAT_RGBA8)
	overview.fill(Color("808080"))
	for i in images.size():
		var image := images[i]
		image.convert(Image.FORMAT_RGBA8)
		image.resize(int(image.get_width() * OVERVIEW_SCALE), int(image.get_height() * OVERVIEW_SCALE), Image.INTERPOLATE_LANCZOS)
		overview.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i(gap + (i % columns) * (cell.x + gap), gap + (i / columns) * (cell.y + gap)))
	overview.save_png(out_dir.path_join("overview_%s.png" % theme))
