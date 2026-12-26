extends Node
## Renders a small showcase map (every tile type, player idle / sliding / falling, ice breaking) to PNG
## screenshots, once per theme; also the player right below and right above a wall (draw order). Needs a real window, so do not pass --headless. From the repository root:
##   godot --path srcs --resolution 1280x720
##       res://tools/art/CaptureShowcase.tscn -- <output dir> [theme,...] [skin,...]
## Without lists it captures every theme in ArtPalette.PALETTES and every skin in PlayerSkins.SKINS.

const SHOWCASE_MAP := [
	"MMMMMMMMMMMMMMMMMMMM",
	"MIGGGGGGMTGGGGGGGEGM",
	"MGGGDDDGGGGGG1GGGGGM",
	"MGMMMGGGBGGGG2GGMMGM",
	"MGMGGGGGGGGGG3GGMGGM",
	"MGGGGTGGDGGGG4GGGGGM",
	"MGGGMMGGGGGGGGGBGGGM",
	"MMMMMMMMMMMMMMMMMMMM",
]
const SPAWN := Vector2i(1, 1)
const FRAGILE := Vector2i(8, 5)
const HOLE := Vector2i(15, 6)
const UNDER_WALL := Vector2i(3, 4)  # Right below a wall: the head must be drawn over the wall
const ABOVE_WALL := Vector2i(3, 2)  # Right above a wall: the feet go behind the raised wall

var out_dir: String


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else OS.get_user_data_dir()
	var themes: Array = args[1].split(",") if args.size() > 1 else ArtPalette.PALETTES.keys()
	var skins: Array = args[2].split(",") if args.size() > 2 else PlayerSkins.SKINS
	for theme in themes:
		for skin in skins:
			await _capture_theme(theme, skin)
	get_tree().quit()


func _capture_theme(theme: String, skin: String) -> void:
	var tag := theme + "_" + skin
	MapManager.set_map_grid(SHOWCASE_MAP.duplicate())
	var level := Node2D.new()
	level.y_sort_enabled = true  # Like the level scenes: walls and players drawn in row order
	add_child(level)
	var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	tilemap.build(MapManager.get_map_grid())
	tilemap.apply_theme(theme)
	level.add_child(tilemap)
	var player: PlayerBase = load(GlobalVariables.player_offline_path).instantiate()
	player.tilemap = tilemap
	player.skin = skin
	_place(player, SPAWN)
	level.add_child(player)
	var camera := Camera2D.new()
	camera.zoom = Vector2(1.75, 1.75)
	camera.position = Vector2(SHOWCASE_MAP[0].length(), SHOWCASE_MAP.size()) * 16.0 + Vector2(0, -4)
	level.add_child(camera)
	camera.make_current()

	await get_tree().create_timer(1.0).timeout
	await _shot(tag + "_1_idle")

	for entry in [[UNDER_WALL, "_1b_under_wall"], [ABOVE_WALL, "_1c_above_wall"]]:
		_place(player, entry[0])
		await get_tree().create_timer(0.1).timeout
		await _shot(tag + entry[1])
	_place(player, SPAWN)

	tilemap.break_ice(FRAGILE)
	await get_tree().create_timer(0.12).timeout
	await _shot(tag + "_2_ice_breaking")

	player.move_direction = PlayerBase.MoveDirection.DOWN
	player.current_animation_direction = PlayerBase.MoveDirection.DOWN
	player.process_movement_request()
	await get_tree().create_timer(0.3).timeout
	await _shot(tag + "_3_sliding")

	await get_tree().create_timer(1.0).timeout
	_place(player, HOLE)
	player.handle_on_hole()
	await get_tree().create_timer(0.3).timeout
	await _shot(tag + "_4_falling")

	level.queue_free()
	await get_tree().process_frame


func _place(player: PlayerBase, cell: Vector2i) -> void:
	player.position = Vector2(cell * 32) + Vector2(16, 16)
	player.current_grid_position = cell


func _shot(file_name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := out_dir.path_join(file_name + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	print("Saved ", path)
