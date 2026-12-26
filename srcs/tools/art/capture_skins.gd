extends Node
## Renders every player skin on a rink, one image per theme: one row per skin with the animation frames
## (idle front x2, walk front, idle back, walk back, idle side, walk side, facing left) and the second
## colour style. Needs a real window, so do not pass --headless. From the repository root:
##   godot --path srcs --resolution 1280x720
##       res://tools/art/CaptureSkins.tscn -- <output dir>

const COLUMNS := [  # [style, frame, flip_h]
	[1, 0, false], [1, 1, false], [1, 3, false], [1, 5, false], [1, 6, false], [1, 7, false], [1, 9, false],
	[1, 10, false], [1, 11, false], [1, 13, false], [1, 11, true], [2, 0, false], [2, 11, false], [2, 7, false],
]
const ROW_GAP := 3


func _ready() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else OS.get_user_data_dir()
	var width := COLUMNS.size() + 2
	var height := PlayerSkins.SKINS.size() * ROW_GAP + 2
	var grid: Array = []
	for y in height:
		var row := ""
		for x in width:
			row += "M" if x == 0 or y == 0 or x == width - 1 or y == height - 1 else "G"
		grid.append(row)
	for theme in ArtPalette.PALETTES:
		var level := Node2D.new()
		level.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(level)
		var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
		tilemap.build(grid)
		tilemap.apply_theme(theme)
		tilemap.get_node("Snow").emitting = false
		level.add_child(tilemap)
		var shadow: Texture2D = load(GlobalVariables.player_offline_path).instantiate().get_node("Body/Shadow").texture
		for s in PlayerSkins.SKINS.size():
			for c in COLUMNS.size():
				var cell_center := Vector2(c + 1, s * ROW_GAP + 2) * 32 + Vector2(16, 16)
				var foot := Sprite2D.new()
				foot.texture = shadow
				foot.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
				foot.scale = Vector2(0.75, 0.3)
				foot.position = cell_center + Vector2(0, 13)
				level.add_child(foot)
				var sprite := Sprite2D.new()
				PlayerSkins.dress(sprite, PlayerSkins.SKINS[s], COLUMNS[c][0])
				sprite.hframes = PlayerSkins.FRAMES
				sprite.frame = COLUMNS[c][1]
				sprite.flip_h = COLUMNS[c][2]
				sprite.position = cell_center
				level.add_child(sprite)
		var camera := Camera2D.new()
		camera.zoom = Vector2.ONE * minf(1152.0 / (width * 32), 648.0 / (height * 32))
		camera.position = Vector2(width, height) * 16.0
		level.add_child(camera)
		camera.make_current()
		await get_tree().create_timer(0.8).timeout
		await RenderingServer.frame_post_draw
		var path := out.path_join("skins_%s.png" % theme)
		get_viewport().get_texture().get_image().save_png(path)
		print("Saved ", path)
		level.queue_free()
		await get_tree().process_frame
	get_tree().quit()
