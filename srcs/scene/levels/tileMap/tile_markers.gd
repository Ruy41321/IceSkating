class_name TileMarkers
extends Node2D
## High-contrast mode (Settings "high_contrast"): bold shapes over the special tiles, so they can be told
## apart by shape and not only by colour (colour-blind friendly, Okabe-Ito yellow plus black and white).
## Cracked ice: yellow dashed frame. Hole: black disc in a white ring. Conveyor: white arrow.
## Exit: white star. Drawn by LevelTileMap above the floor and below walls and players.

const TILE := 32.0
const OUTLINE := Color.BLACK
const LIGHT := Color.WHITE
const WARNING := Color("f0e442")
const ARROWS := {"1": Vector2.RIGHT, "2": Vector2.LEFT, "3": Vector2.DOWN, "4": Vector2.UP}

var grid: Array = []  # The level's character grid (same format as the .map files)


func set_grid(new_grid: Array) -> void:
	grid = new_grid.duplicate()
	queue_redraw()


func set_cell_char(cell: Vector2i, ch: String) -> void:
	"""A tile changed during play (fragile ice broke into a hole)"""
	if cell.y < grid.size() and cell.x < grid[cell.y].length():
		var row: String = grid[cell.y]
		grid[cell.y] = row.substr(0, cell.x) + ch + row.substr(cell.x + 1)
		queue_redraw()


func _draw() -> void:
	for y in grid.size():
		for x in grid[y].length():
			var center := Vector2(x, y) * TILE + Vector2(TILE, TILE) / 2.0
			match grid[y][x]:
				"D": _draw_fragile(center)
				"B": _draw_hole(center)
				"E": _draw_star(center)
				"1", "2", "3", "4": _draw_arrow(center, ARROWS[grid[y][x]])


func _draw_fragile(center: Vector2) -> void:
	var rect := Rect2(center - Vector2(12, 12), Vector2(24, 24))
	draw_rect(rect, OUTLINE, false, 5.0)
	var corners := [rect.position, rect.position + Vector2(rect.size.x, 0), rect.end, rect.position + Vector2(0, rect.size.y)]
	for i in 4:  # Dashed: two dashes per side
		var from: Vector2 = corners[i]
		var to: Vector2 = corners[(i + 1) % 4]
		draw_line(from, from.lerp(to, 0.35), WARNING, 3.0)
		draw_line(from.lerp(to, 0.65), to, WARNING, 3.0)


func _draw_hole(center: Vector2) -> void:
	draw_circle(center, 13.0, OUTLINE)
	draw_arc(center, 11.0, 0.0, TAU, 24, LIGHT, 2.5, true)
	draw_circle(center, 7.0, OUTLINE)


func _draw_arrow(center: Vector2, direction: Vector2) -> void:
	var side := direction.orthogonal()
	var points := PackedVector2Array([
		center + direction * 11, center + side * 9, center + side * 3, center + side * 3 - direction * 10,
		center - side * 3 - direction * 10, center - side * 3, center - side * 9,
	])
	draw_colored_polygon(points, LIGHT)
	points.append(points[0])
	draw_polyline(points, OUTLINE, 2.0, true)


func _draw_star(center: Vector2) -> void:
	var points := PackedVector2Array()
	for i in 10:
		var radius := 12.0 if i % 2 == 0 else 5.0
		points.append(center + Vector2.UP.rotated(i * TAU / 10.0) * radius)
	draw_colored_polygon(points, LIGHT)
	points.append(points[0])
	draw_polyline(points, OUTLINE, 2.0, true)
