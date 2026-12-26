class_name MapTerrain

static func is_valid_position(x: int, y: int, width: int, height: int) -> bool:
	return x >= 0 and x < width and y >= 0 and y < height

static func is_terrain_type(map: Array, x: int, y: int, terrain_types: Array) -> bool:
	return map[y][x] in terrain_types

static func is_wall(map: Array, x: int, y: int) -> bool:
	return map[y][x] == MapConstants.TERRAIN.WALL

static func is_ice(map: Array, x: int, y: int) -> bool:
	return map[y][x] == MapConstants.TERRAIN.ICE

static func is_stopping_terrain(map: Array, x: int, y: int) -> bool:
	return is_terrain_type(map, x, y, [MapConstants.TERRAIN.NORMAL, MapConstants.TERRAIN.START, MapConstants.TERRAIN.END])

static func is_conveyor_belt(map: Array, x: int, y: int) -> bool:
	return is_terrain_type(map, x, y, [MapConstants.TERRAIN.CONVEYOR_RIGHT, MapConstants.TERRAIN.CONVEYOR_LEFT, MapConstants.TERRAIN.CONVEYOR_DOWN, MapConstants.TERRAIN.CONVEYOR_UP])

static func get_conveyor_direction(map: Array, x: int, y: int) -> int:
	var conveyors = {
		MapConstants.TERRAIN.CONVEYOR_RIGHT: MapConstants.DIRECTIONS.RIGHT,
		MapConstants.TERRAIN.CONVEYOR_LEFT: MapConstants.DIRECTIONS.LEFT, 
		MapConstants.TERRAIN.CONVEYOR_DOWN: MapConstants.DIRECTIONS.DOWN,
		MapConstants.TERRAIN.CONVEYOR_UP: MapConstants.DIRECTIONS.UP
	}
	return conveyors.get(map[y][x], -1)

static func is_fragile_ice(map: Array, x: int, y: int) -> bool:
	return map[y][x] == MapConstants.TERRAIN.FRAGILE_ICE
		
static func is_deadly_terrain(map: Array, x: int, y: int) -> bool:
	return is_terrain_type(map, x, y, [MapConstants.TERRAIN.HOLE, MapConstants.TERRAIN.BROKEN_ICE])

static func break_ice_dict(map: Array, ice_broken_dict: Dictionary) -> Array:
	for pos in ice_broken_dict.keys():
		map[pos.y][pos.x] = MapConstants.TERRAIN.BROKEN_ICE
	return map

static func reset_broken_ice(map: Array, ice_broken_dict: Dictionary) -> Array:
	for pos in ice_broken_dict.keys():
		map[pos.y][pos.x] = MapConstants.TERRAIN.FRAGILE_ICE
	return map

static func create_simulate_move_result_dict(new_pos: Vector2i, map: Array, ice_broken: Dictionary) -> Array:
	map = reset_broken_ice(map, ice_broken)
	return [new_pos, ice_broken]

# Simulates one move, sliding included
static func simulate_move(map: Array, ice_broken_dict: Dictionary, x: int, y: int, dx: int, dy: int) -> Array:
	var width = map[0].size()
	var height = map.size()
	var start_pos = Vector2i(x, y)  # Returned if the move turns out to be a loop
		
	var new_pos = Vector2i(x + dx, y + dy)
		
	# Is the first step possible?
	if not is_valid_position(new_pos.x, new_pos.y, width, height) or is_wall(map, new_pos.x, new_pos.y):
		return [Vector2i(x, y), ice_broken_dict]
		
	map = break_ice_dict(map, ice_broken_dict)
	
	if is_deadly_terrain(map, new_pos.x, new_pos.y):
		return create_simulate_move_result_dict(new_pos, map, ice_broken_dict)
		
	# Copy the dictionary (much faster than an array)
	var new_ice_broken = ice_broken_dict.duplicate()

	# Was it fragile ice BEFORE the map changes?
	var was_fragile_ice = is_fragile_ice(map, new_pos.x, new_pos.y)
	
	# IMPORTANT: do not break fragile ice at once, only record it for later
	# Fragile ice can be crossed, but it breaks when the player LEAVES it
	if was_fragile_ice:
		new_ice_broken[new_pos] = true
		# The tile is NOT changed yet: that happens at the end
		
	var current_direction = Vector2i(dx, dy)
	
	# Loop detection: keep track of the conveyor belts visited
	var visited_conveyors = {}
	
	# Conveyor belts and sliding are handled together
	var iterations = 0
	var MAX_ITERATIONS = max(width, height) * 2  # High enough for complex conveyor belts
	
	while iterations < MAX_ITERATIONS:
		iterations += 1
		
		# First follow ALL the consecutive conveyor belts from the current position
		var conveyor_processed = false
		var conveyor_iterations = 0
		var MAX_CONVEYOR_ITERATIONS = 15  # Limit of consecutive conveyor belts
		
		while is_conveyor_belt(map, new_pos.x, new_pos.y) and conveyor_iterations < MAX_CONVEYOR_ITERATIONS:
			conveyor_processed = true
			conveyor_iterations += 1
			
			# Unique key of this conveyor belt (position + direction of arrival)
			var conveyor_key = str(new_pos.x) + "," + str(new_pos.y) + "," + str(current_direction.x) + "," + str(current_direction.y)
			
			# Already visited with this direction: it is a loop!
			if conveyor_key in visited_conveyors:
				# The starting position means "no progress"
				return create_simulate_move_result_dict(start_pos, map, ice_broken_dict)
			
			# Mark this conveyor belt as visited
			visited_conveyors[conveyor_key] = true
			
			var conv_dir = get_conveyor_direction(map, new_pos.x, new_pos.y)
			var new_dir = MapConstants.DIRECTION_VECTORS[conv_dir]
			var pushed_pos = Vector2i(new_pos.x + new_dir[0], new_pos.y + new_dir[1])
			
			if not is_valid_position(pushed_pos.x, pushed_pos.y, width, height) or is_wall(map, pushed_pos.x, pushed_pos.y):
				break
				
			if is_deadly_terrain(map, pushed_pos.x, pushed_pos.y):
				new_pos = pushed_pos
				return create_simulate_move_result_dict(new_pos, map, new_ice_broken)
			
			new_pos = pushed_pos
			current_direction = Vector2i(new_dir[0], new_dir[1])
			
			# Fragile ice after each push of a conveyor belt
			var was_fragile_ice_here = is_fragile_ice(map, new_pos.x, new_pos.y)
			if was_fragile_ice_here:
				map[new_pos.y][new_pos.x] = MapConstants.TERRAIN.BROKEN_ICE
				new_ice_broken[new_pos] = true
			
			# Stopping terrain ends the chain of conveyor belts
			if is_stopping_terrain(map, new_pos.x, new_pos.y):
				break
		
		# After all the conveyor belts: does the player stop here?
		if is_stopping_terrain(map, new_pos.x, new_pos.y):
			break
			
		if is_deadly_terrain(map, new_pos.x, new_pos.y):
			break
		
		# Is it on ice NOW (whatever it was before)?
		var current_is_fragile = is_fragile_ice(map, new_pos.x, new_pos.y)
		var current_is_ice = is_ice(map, new_pos.x, new_pos.y)
		var is_on_ice = current_is_ice or current_is_fragile
		
		# Neither on ice nor pushed by a conveyor belt: stop
		if not is_on_ice and not conveyor_processed:
			break
		
		# On ice: keep sliding in the current direction
		if is_on_ice:
			var next_pos = Vector2i(new_pos.x + current_direction.x, new_pos.y + current_direction.y)
			
			if not is_valid_position(next_pos.x, next_pos.y, width, height) or is_wall(map, next_pos.x, next_pos.y):
				break
			
			new_pos = next_pos
			
			# Record the fragile ice crossed while sliding (do not break it yet)
			var fragile_at_next = is_fragile_ice(map, new_pos.x, new_pos.y)
			if fragile_at_next:
				new_ice_broken[new_pos] = true
		
		# Next iteration: conveyor belts and sliding again from the new position
	
	# AT THE END: break all the fragile ice crossed
	for pos in new_ice_broken:
		if is_fragile_ice(map, pos.x, pos.y):
			map[pos.y][pos.x] = MapConstants.TERRAIN.BROKEN_ICE
	
	return create_simulate_move_result_dict(new_pos, map, new_ice_broken)
