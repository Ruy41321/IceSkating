class_name MiniMap
extends Control
## A small square picture of a level, drawn with the tiles of the theme (same characters as the .map format). Quick play
## shows one per difficulty: the harder, the larger the map and the more there is on it.

const EXAMPLES := {
	"easy": [
		"MMMMMMM",
		"MGGGGEM",
		"MGTGGGM",
		"MGGGGGM",
		"MGGGTGM",
		"MIGGGGM",
		"MMMMMMM"],
	"medium": [
		"MMMMMMMMMMM",
		"MGGGGGMGGEM",
		"MGTGGGGGGGM",
		"MGGGBGGGTGM",
		"MMGGGGGGGGM",
		"MGG1111GGGM",
		"MGGGGGGGMMM",
		"MGTGGBGGGGM",
		"MGGGGGGGGTM",
		"MIGGMGGGGGM",
		"MMMMMMMMMMM"],
	"hard": [
		"MMMMMMMMMMMMMMMM",
		"MGGGGBGGMGGGGGEM",
		"MGMGGGGGGGGTGGGM",
		"MGGG3GGDDGGGGBGM",
		"MTGG3GGGGGMMGGGM",
		"MGGG3GBGGGMGGGGM",
		"MMMGGGGGTGGGG4GM",
		"MGGGGDGGGGGGG4GM",
		"MGBGGDGGMMGGG4TM",
		"MGGGTGGGMGGBGGGM",
		"MGGGGGGGGGGGGGGM",
		"MGMM2222GGDGGMMM",
		"MGGGGGGGBGDGGGGM",
		"MGTGGBGGGGGGTGGM",
		"MIGGGGGMGGGBGGGM",
		"MMMMMMMMMMMMMMMM"],
}
const TILE := 32.0
const WALL_SIZE := Vector2(32, 40)  # A raised wall covers a part of the cell above

var _grid: Array
var _floor: Texture2D
var _walls: Texture2D


func _init(grid: Array, theme_name: String) -> void:
	_grid = grid
	_floor = load(ArtPalette.FLOOR_TEXTURE % theme_name)
	_walls = load(ArtPalette.WALL_TEXTURE % theme_name)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	resized.connect(func(): custom_minimum_size.y = size.x + size.x / _grid.size() / 4.0)  # Square, and the top of the walls


func _draw() -> void:
	var cell := size.x / _grid.size()
	var origin := Vector2(0, cell / 4.0)
	for walls in [false, true]:  # Walls over the floor
		for y in _grid.size():
			for x in _grid[y].length():
				var corner := origin + Vector2(x, y) * cell
				if walls and _grid[y][x] == "M":
					var variant := LevelTileMap.wall_atlas_coords(_grid, Vector2i(x, y))
					draw_texture_rect_region(_walls, Rect2(corner - Vector2(0, cell / 4.0), WALL_SIZE / TILE * cell), Rect2(Vector2(variant) * WALL_SIZE, WALL_SIZE))
				elif not walls and _grid[y][x] != "M":
					var tile: Vector2 = GlobalVariables.tile_mapping[_grid[y][x]]
					draw_texture_rect_region(_floor, Rect2(corner, Vector2.ONE * cell), Rect2(tile * TILE, Vector2.ONE * TILE).grow(-0.5))
