class_name MapPathfinding

class PathResult:
	var min_moves: int
	var full_path: Array[int]
		
	func _init(moves: int = 0, path: Array[int] = []):
		min_moves = moves
		full_path = path

class SearchResult:
	var distance: Array
	var parent: Array
	var end_dir: int  # Direction of the state in which the exit was reached with minimum cost

	func _init(dist: Array, par: Array, dir: int):
		distance = dist
		parent = par
		end_dir = dir

static func create_3d_array(width: int, height: int, depth: int, default_value = null):
	var array = []
	for y in range(height):
		var row = []
		for x in range(width):
			var dirs = []
			for d in range(depth):
				dirs.append(default_value)
			row.append(dirs)
		array.append(row)
	return array

# 0-1 BFS over states (x, y, last direction). A move costs 1 when it is the first move or changes
# direction, 0 when it repeats the previous direction. States are processed level by level (one list
# per cost), so the first time the exit is taken out of a list its cost is minimal.
# Each state remembers the broken-ice set of the path that reached it first with its final cost;
# moves are simulated with that set, so the returned path is always a real one (see G2 in
# Documentation/09_Known_Issues.md for the paths this approximation can miss).
static func run_search(map: Array, start_x: int, start_y: int, end_x: int, end_y: int, max_moves: int) -> SearchResult:
	var width = map[0].size()
	var height = map.size()
	var initial = MapConstants.DIRECTIONS.INITIAL

	var distance = create_3d_array(width, height, 5, -1)
	var parent = create_3d_array(width, height, 5, [-1, -1, -1])
	var broken_ice = create_3d_array(width, height, 5, {})

	distance[start_y][start_x][initial] = 0
	var current_level = [[start_x, start_y, initial]]  # States with cost == cost
	var cost = 0

	while not current_level.is_empty() and cost <= max_moves:
		var next_level = []  # States with cost == cost + 1
		var i = 0
		while i < current_level.size():  # current_level grows while iterating (0-cost moves)
			var x = current_level[i][0]
			var y = current_level[i][1]
			var last_dir = current_level[i][2]
			i += 1

			if distance[y][x][last_dir] != cost:
				continue  # Stale entry: the state was reached later with a lower cost

			if x == end_x and y == end_y:
				return SearchResult.new(distance, parent, last_dir)

			var ice = broken_ice[y][x][last_dir]
			for dir in range(4):
				var dir_vec = MapConstants.DIRECTION_VECTORS[dir]
				var result = MapTerrain.simulate_move(map, ice, x, y, dir_vec[0], dir_vec[1])
				var pos = result[0]
				var new_ice_broken = result[1]

				if (pos.x == x and pos.y == y) or MapTerrain.is_deadly_terrain(map, pos.x, pos.y) or new_ice_broken.has(pos):
					continue

				var move_cost = 0 if dir == last_dir else 1  # last_dir == INITIAL never equals dir
				var new_distance = cost + move_cost
				var old_distance = distance[pos.y][pos.x][dir]
				if old_distance != -1 and old_distance <= new_distance:
					continue

				distance[pos.y][pos.x][dir] = new_distance
				parent[pos.y][pos.x][dir] = [x, y, last_dir]
				broken_ice[pos.y][pos.x][dir] = new_ice_broken
				if move_cost == 0:
					current_level.append([pos.x, pos.y, dir])
				else:
					next_level.append([pos.x, pos.y, dir])
		current_level = next_level
		cost += 1
	return null  # No path within max_moves

static func reconstruct_full_move_path(parent: Array, start_x: int, start_y: int, end_x: int, end_y: int, end_dir: int) -> Array[int]:
	var full_moves: Array[int] = []
	var trace_x = end_x
	var trace_y = end_y
	var trace_dir = end_dir

	while not (trace_x == start_x and trace_y == start_y and trace_dir == MapConstants.DIRECTIONS.INITIAL):
		full_moves.append(trace_dir)
		var parent_info = parent[trace_y][trace_x][trace_dir]
		trace_x = parent_info[0]
		trace_y = parent_info[1]
		trace_dir = parent_info[2]

	full_moves.reverse()
	return full_moves

static func calculate_min_moves_and_path(map: Array, start_x: int, start_y: int, end_x: int, end_y: int, max_moves: int) -> PathResult:
	var search = run_search(map, start_x, start_y, end_x, end_y, max_moves)
	if search == null:
		return PathResult.new(-1, [])
	var min_moves = search.distance[end_y][end_x][search.end_dir]
	return PathResult.new(min_moves, reconstruct_full_move_path(search.parent, start_x, start_y, end_x, end_y, search.end_dir))
