extends RefCounted
# Tests for MapPathfinding (G1). Run through tests/run_tests.gd.

const R = MapConstants.DIRECTIONS.RIGHT

var failures := 0

func run() -> int:
	test_cheapest_path_needs_more_moves()
	test_unsolvable_map()
	test_random_maps_against_reference()
	return failures

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", message)

static func parse(rows: Array) -> Dictionary:
	var map = []
	var start = Vector2i(-1, -1)
	var end = Vector2i(-1, -1)
	for y in rows.size():
		var row = []
		for x in rows[y].length():
			var ch = rows[y][x]
			row.append(ch)
			if ch == "I": start = Vector2i(x, y)
			if ch == "E": end = Vector2i(x, y)
		map.append(row)
	return {"map": map, "start": start, "end": end}

# The optimum (cost 1) is four moves to the right, stopping on each T. A cost-3 path
# (up, right, down) needs only three moves: the old FIFO search returned it first, and with
# max_moves = 1 it gave up as soon as it dequeued a cost-2 state.
func test_cheapest_path_needs_more_moves() -> void:
	var m = parse([
		"MMMMMMMMMM",
		"MGGGGGGGGM",
		"MIGTGTGTEM",
		"MMMMMMMMMM",
	])
	for max_moves in [999, 1]:
		var result = MapPathfinding.calculate_min_moves_and_path(m.map, m.start.x, m.start.y, m.end.x, m.end.y, max_moves)
		check(result.min_moves == 1, "max_moves %d: expected min_moves 1, got %d" % [max_moves, result.min_moves])
		check(result.full_path == [R, R, R, R], "max_moves %d: unexpected path %s" % [max_moves, result.full_path])
	var none = MapPathfinding.calculate_min_moves_and_path(m.map, m.start.x, m.start.y, m.end.x, m.end.y, 0)
	check(none.min_moves == -1, "max_moves 0 must find nothing, got %d" % none.min_moves)

func test_unsolvable_map() -> void:
	var m = parse([
		"MMMMMM",
		"MIGMEM",
		"MMMMMM",
	])
	var result = MapPathfinding.calculate_min_moves_and_path(m.map, m.start.x, m.start.y, m.end.x, m.end.y, 999)
	check(result.min_moves == -1, "unsolvable map: expected -1, got %d" % result.min_moves)

# Random generated maps: the returned path must be real (replayed with the broken-ice state it
# creates) and cost exactly min_moves. On maps without fragile ice the result must equal an
# independent exact reference (Bellman-Ford style relaxation until nothing changes).
func test_random_maps_against_reference() -> void:
	seed(12345)
	var compared := 0
	for i in 150:
		var difficulty = 1 + i % 5
		var size = 10 + randi() % 10
		var positions = [0, 0, 0, 0]
		var map = MapGeneration.generate_single_map(size, size, difficulty, positions)
		var result = MapPathfinding.calculate_min_moves_and_path(map, positions[0], positions[1], positions[2], positions[3], 999)
		if result.min_moves != -1:
			check(replay_cost(map, positions, result.full_path) == result.min_moves, "map %d: replayed path does not match min_moves" % i)
		if not has_fragile_ice(map):
			compared += 1
			var expected = reference_min_cost(map, positions)
			check(result.min_moves == expected, "map %d: expected %d, got %d" % [i, expected, result.min_moves])
	check(compared > 20, "too few maps without fragile ice compared (%d)" % compared)
	print("  random maps compared with reference: ", compared)

static func has_fragile_ice(map: Array) -> bool:
	for row in map:
		if MapConstants.TERRAIN.FRAGILE_ICE in row:
			return true
	return false

# Replays the moves; returns their cost, or -2 if the path is not valid or does not end on the exit.
static func replay_cost(map: Array, positions: Array, path: Array) -> int:
	var pos = Vector2i(positions[0], positions[1])
	var ice = {}
	var cost = 0
	var last_dir = MapConstants.DIRECTIONS.INITIAL
	for dir in path:
		var v = MapConstants.DIRECTION_VECTORS[dir]
		var result = MapTerrain.simulate_move(map, ice, pos.x, pos.y, v[0], v[1])
		if result[0] == pos or MapTerrain.is_deadly_terrain(map, result[0].x, result[0].y) or result[1].has(result[0]):
			return -2
		pos = result[0]
		ice = result[1]
		cost += 0 if dir == last_dir else 1
		last_dir = dir
	return cost if pos == Vector2i(positions[2], positions[3]) else -2

static func reference_min_cost(map: Array, positions: Array) -> int:
	var best = {Vector3i(positions[0], positions[1], MapConstants.DIRECTIONS.INITIAL): 0}
	var changed = true
	while changed:
		changed = false
		for state in best.keys():
			for dir in 4:
				var v = MapConstants.DIRECTION_VECTORS[dir]
				var result = MapTerrain.simulate_move(map, {}, state.x, state.y, v[0], v[1])
				var pos: Vector2i = result[0]
				if pos == Vector2i(state.x, state.y) or MapTerrain.is_deadly_terrain(map, pos.x, pos.y):
					continue
				var cost = best[state] + (0 if dir == state.z else 1)
				var key = Vector3i(pos.x, pos.y, dir)
				if not best.has(key) or best[key] > cost:
					best[key] = cost
					changed = true
	var min_cost = -1
	for state in best:
		if state.x == positions[2] and state.y == positions[3] and (min_cost == -1 or best[state] < min_cost):
			min_cost = best[state]
	return min_cost
