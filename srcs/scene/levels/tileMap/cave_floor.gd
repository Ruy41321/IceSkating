class_name CaveFloor
extends Node2D
## The cave around a level, seen when the view is larger than the map (Documentation/10_Art_Style.md). Purely visual.
## Four rectangles around the map, one draw call: the pixels under the map are not paid for. The objects on it are drawn by the child CaveProps.

const OVERLAP := 32.0  # Under the outer walls, whose corners are rounded


var map_size := Vector2.ZERO


func setup(new_map_size: Vector2, palette: Dictionary, map_seed: int) -> void:
	var bank_width := clampf(maxf(new_map_size.x, new_map_size.y) * 0.06, 45.0, 90.0)
	map_size = new_map_size
	material.set_shader_parameter("map_size", map_size)
	material.set_shader_parameter("detail", 0.45 if Settings.get_value("high_contrast") else 1.0)
	material.set_shader_parameter("motion", 1.0 if Settings.particles_enabled() else 0.0)
	material.set_shader_parameter("bank_width", bank_width)
	for color in ["dark", "base", "light", "snow", "snow_shade", "far", "glow_a", "glow_b"]:
		material.set_shader_parameter(color, palette["cave_" + color])
	$Props.setup(map_size, bank_width, palette, map_seed)
	queue_redraw()


func covered_rect() -> Rect2:
	"""Everything the camera can show: with the whole map in view, a screen up to 5 times wider than tall (or taller
	than wide) and up to 4096 px larger than the map"""
	return Rect2(Vector2.ZERO, map_size).grow(2048.0 + 3.0 * maxf(map_size.x, map_size.y))


func _draw() -> void:
	var all := covered_rect()
	var inner := Rect2(Vector2.ZERO, map_size).grow(-OVERLAP)
	draw_rect(Rect2(all.position, Vector2(all.size.x, inner.position.y - all.position.y)), Color.WHITE)
	draw_rect(Rect2(all.position.x, inner.end.y, all.size.x, all.end.y - inner.end.y), Color.WHITE)
	draw_rect(Rect2(all.position.x, inner.position.y, inner.position.x - all.position.x, inner.size.y), Color.WHITE)
	draw_rect(Rect2(inner.end.x, inner.position.y, all.end.x - inner.end.x, inner.size.y), Color.WHITE)
