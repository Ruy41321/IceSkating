extends RefCounted
# The cave around a level: its objects never touch the level and are the same for the same map
# (how far the cave reaches is checked with the real camera in test_player_cam.gd). Run through tests/run_tests.gd.

var failures := 0


func run() -> int:
	for cells in [Vector2i(10, 10), Vector2i(18, 18), Vector2i(50, 12), Vector2i(55, 55)]:
		var grid := []
		for y in cells.y:
			grid.append("M".repeat(cells.x))
		var props := _props(grid)
		var level := Rect2(Vector2.ZERO, Vector2(cells) * 32.0)
		check(props.size() > 10 and props.size() < 400, "map %s: %d objects" % [cells, props.size()])
		check(props.all(func(prop): return not prop.rect.intersects(level)), "map %s: no object over the level" % cells)
		check(props == _props(grid), "map %s: always the same objects" % cells)
		grid[1] = "MI" + "M".repeat(cells.x - 2)
		check(props != _props(grid), "map %s: another map has other objects" % cells)
	return failures


func _props(grid: Array) -> Array:
	var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	tilemap.build(grid)
	var props: Array = tilemap.get_node("CaveFloor/Props").props.duplicate(true)
	tilemap.free()
	return props


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)
