class_name LevelTileMap
extends TileMapLayer
## Draws a level from its character grid in the 2.5D style (Documentation/10_Art_Style.md):
## the cave around it (CaveFloor), floor tiles on this layer, wall contact shadows and raised walls on the child layers, falling snow,
## ice shards, a vignette and a fade-in, in the day or night theme (ArtPalette). Settings: particles
## (snow, shards) can be turned off; high contrast adds TileMarkers over the special tiles.
## Purely visual: game rules read the grid, never these layers.

const FLOOR_SOURCE := 0
const WALL_SOURCE := 1
const SHADOW_ATLAS_ROW := 3        # Contact shadows start at this row of the floor atlas
const CELLS_PER_SNOWFLAKE := 12
const SNOW_MARGIN := Vector2(14, 4)  # Cells: the snow also falls in the cave around a small map
const MAX_SNOWFLAKES := 250
const FADE_IN_SECONDS := 0.5
const ICE_SHARDS := preload("res://scene/levels/tileMap/IceShards.tscn")


var _map_size := Vector2.ZERO  # Pixels
var _map_seed := 0  # Places the objects of the cave
var background := Color.BLACK  # Clear colour of the current theme
var markers: TileMarkers  # High-contrast shapes, only when the setting is on


func _ready() -> void:
	RenderingServer.set_default_clear_color(background)
	create_tween().tween_property($Overlay/Fade, "modulate:a", 0.0, FADE_IN_SECONDS)


func _exit_tree() -> void:
	RenderingServer.set_default_clear_color(ProjectSettings.get_setting("rendering/environment/defaults/default_clear_color"))


func apply_theme(theme: String) -> void:
	"""Switch tiles, shader colours and overlay to an ArtPalette theme"""
	var palette := ArtPalette.get_palette(theme)
	var floor_source: TileSetAtlasSource = tile_set.get_source(FLOOR_SOURCE)
	floor_source.texture = load(ArtPalette.FLOOR_TEXTURE % theme)
	tile_set.get_source(WALL_SOURCE).texture = load(ArtPalette.WALL_TEXTURE % theme)
	floor_source.get_tile_data(GlobalVariables.tile_mapping["E"], 0).material.set_shader_parameter("glow_color", palette.accent)
	$Overlay/Vignette.material.set_shader_parameter("tint", palette.vignette)
	$Overlay/Fade.color = palette.background
	$CaveFloor.setup(_map_size, palette, _map_seed)
	background = palette.background
	if is_inside_tree():
		RenderingServer.set_default_clear_color(background)


func build(grid: Array) -> Vector2i:
	"""Fill the layers from the grid. Returns the entrance (I) cell, (-1, -1) if there is none."""
	var spawn_cell := Vector2i(-1, -1)
	_map_size = Vector2(grid[0].length(), grid.size()) * Vector2(tile_set.tile_size) if not grid.is_empty() else Vector2.ZERO
	_map_seed = hash(grid)
	apply_theme(ArtPalette.current_theme())
	clear()
	$Shadows.clear()
	$Walls.clear()
	for y in grid.size():
		for x in grid[y].length():
			var ch: String = grid[y][x]
			var cell := Vector2i(x, y)
			if not GlobalVariables.tile_mapping.has(ch):
				GlobalVariables.d_warning("Unrecognized character in grid: '%s' at %s" % [ch, cell], "MAP_MANAGEMENT")
			elif ch == "M":
				$Walls.set_cell(cell, WALL_SOURCE, wall_atlas_coords(grid, cell))
			else:
				set_cell(cell, GlobalVariables.tile_id_mapping[ch], GlobalVariables.tile_mapping[ch])
				_set_wall_shadow(grid, cell)
				if ch == "I":
					spawn_cell = cell
	_setup_snow(grid)
	if Settings.get_value("high_contrast"):
		if markers == null:
			markers = TileMarkers.new()
			markers.z_index = 1  # Like the wall shadows: above the floor, below walls and players
			add_child(markers)
		markers.set_grid(grid)
	elif markers:
		markers.queue_free()
		markers = null
	return spawn_cell


func break_ice(cell: Vector2i) -> void:
	"""Turn fragile ice into a hole with a burst of ice shards"""
	set_cell(cell, GlobalVariables.tile_id_mapping["B"], GlobalVariables.tile_mapping["B"])
	if markers:
		markers.set_cell_char(cell, "B")
	if not Settings.particles_enabled():
		return
	var shards: CPUParticles2D = ICE_SHARDS.instantiate()
	shards.position = map_to_local(cell)
	shards.finished.connect(shards.queue_free)
	add_child(shards)


static func _is_wall(grid: Array, cell: Vector2i) -> bool:
	return cell.y >= 0 and cell.y < grid.size() and cell.x >= 0 and cell.x < grid[cell.y].length() \
		and grid[cell.y][cell.x] == "M"


static func wall_atlas_coords(grid: Array, cell: Vector2i) -> Vector2i:
	"""Wall variant from its wall neighbours: up(1) + down(2) + left(4) + right(8)"""
	var mask := int(_is_wall(grid, cell + Vector2i.UP)) + 2 * int(_is_wall(grid, cell + Vector2i.DOWN)) \
		+ 4 * int(_is_wall(grid, cell + Vector2i.LEFT)) + 8 * int(_is_wall(grid, cell + Vector2i.RIGHT))
	return Vector2i(mask % 4, mask / 4)


func _set_wall_shadow(grid: Array, cell: Vector2i) -> void:
	"""Soft shadow cast on a floor cell by walls above / left / above-left of it (light from top-left)"""
	var mask := int(_is_wall(grid, cell + Vector2i.UP)) + 2 * int(_is_wall(grid, cell + Vector2i.LEFT)) \
		+ 4 * int(_is_wall(grid, cell + Vector2i(-1, -1)))
	if mask > 0:
		$Shadows.set_cell(cell, FLOOR_SOURCE, Vector2i(mask % 4, SHADOW_ATLAS_ROW + mask / 4))


func _setup_snow(grid: Array) -> void:
	"""Spread the snowfall over the whole map and a margin around it, with a density independent of its size"""
	if grid.is_empty():
		return
	var cells := _map_size / Vector2(tile_set.tile_size) + SNOW_MARGIN * 2.0
	var snow: CPUParticles2D = $Snow
	snow.visible = Settings.particles_enabled()
	snow.emitting = snow.visible
	snow.position = _map_size / 2.0
	snow.emission_rect_extents = cells * Vector2(tile_set.tile_size) / 2.0
	snow.amount = clampi(int(cells.x * cells.y) / CELLS_PER_SNOWFLAKE, 10, MAX_SNOWFLAKES)
	if snow.emitting:
		snow.restart()
