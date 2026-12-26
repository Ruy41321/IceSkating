class_name CaveProps
extends Node2D
## Crystals, rocks and stalagmites scattered in the cave around a level, thinner far from it. The same map always gets
## the same ones. Purely visual. One atlas, so one draw call: shadows and glows are in it too.
## Atlas (tools/art/make_artwork.py), cells of CELL px: a row per kind with 4 variants, then a soft spot used for shadows and glows.

const TEXTURE := preload("res://assets/tileset/cave_props.png")
const CELL := 160.0
const FOOT := 150.0  # Where the objects touch the ground in their cell
const VARIANTS := 4
const SPOT_CELL := Vector2(0, 3)
enum Kind { CRYSTALS, ROCKS, STALAGMITES }
const KIND_WEIGHTS := [Kind.CRYSTALS, Kind.ROCKS, Kind.ROCKS, Kind.STALAGMITES]

var props: Array[Dictionary] = []  # kind, variant, rect; sorted from the back to the front
var _colors: Dictionary


func setup(map_size: Vector2, bank_width: float, palette: Dictionary, map_seed: int) -> void:
	_colors = palette
	modulate.a = 0.5 if Settings.get_value("high_contrast") else 1.0
	_scatter(map_size, bank_width, map_seed)
	queue_redraw()


func _scatter(map_size: Vector2, bank_width: float, map_seed: int) -> void:
	"""At most one object per square of a grid, always clear of the level"""
	props.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	var step := bank_width * 2.9
	var reach := Vector2(600.0 + 1.5 * maxf(map_size.x, map_size.y), 600.0)
	var level := Rect2(Vector2.ZERO, map_size).grow(bank_width * 0.5)
	var columns := ceili((map_size.x + 2.0 * reach.x) / step)
	for y in ceili((map_size.y + 2.0 * reach.y) / step):
		for x in columns:
			var foot := (Vector2(x, y) + Vector2(rng.randf_range(0.15, 0.85), rng.randf_range(0.15, 0.85))) * step - reach
			var size := CELL * rng.randf_range(0.5, 0.85) * bank_width / 45.0
			var prop := {"kind": KIND_WEIGHTS[rng.randi() % KIND_WEIGHTS.size()], "variant": rng.randi() % VARIANTS,
				"rect": Rect2(foot - Vector2(0.5, FOOT / CELL) * size, Vector2(size, size))}
			var distance := foot.distance_to(foot.clamp(Vector2.ZERO, map_size))
			var chance := lerpf(0.7, 0.3, minf(distance / (step * 5.0), 1.0))
			if rng.randf() < chance and not prop.rect.intersects(level):
				props.append(prop)
	props.sort_custom(func(a, b): return a.rect.end.y < b.rect.end.y)


func _draw() -> void:
	for prop in props:
		var rect: Rect2 = prop.rect
		_draw_cell(SPOT_CELL, Rect2(rect.position + rect.size * Vector2(0.06, 0.62), rect.size * Vector2(1.0, 0.5)), _colors.shadow)
		if prop.kind == Kind.CRYSTALS:
			_draw_cell(SPOT_CELL, rect.grow(rect.size.x * 0.45), _colors.cave_crystal_glow)
		_draw_cell(Vector2(prop.variant, prop.kind), rect, _colors.cave_crystal if prop.kind == Kind.CRYSTALS else _colors.cave_rock)


func _draw_cell(cell: Vector2, rect: Rect2, color: Color) -> void:
	draw_texture_rect_region(TEXTURE, rect, Rect2(cell * CELL, Vector2(CELL, CELL)), color)
