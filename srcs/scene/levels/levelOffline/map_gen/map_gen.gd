class_name Map_gen
extends RefCounted  # One instance per generation: several can run at the same time in different threads

const ATTEMPTS_PER_FRAME = 10  # generate_map: how often the engine gets its turn

static var is_closing := false  # The game is quitting: every generation gives up at its next attempt

var attempts: int = 0


func generate_map(map_name: String, difficulty: String) -> int:
	"""Generate a map and save it, letting the engine run every few attempts (browsers without threads).
	Returns 0 on success, negative on failure"""
	var config = _get_valid_config(difficulty)
	while not config.is_empty() and attempts < config.max_attempts:
		if _try_attempts(map_name, config, ATTEMPTS_PER_FRAME):
			return 0
		await Engine.get_main_loop().process_frame
	return _generation_error(config)

func generate_map_sync(map_name: String, difficulty: String) -> int:
	"""The same without pauses, for threads"""
	var config = _get_valid_config(difficulty)
	if not config.is_empty() and _try_attempts(map_name, config, config.max_attempts):
		return 0
	return _generation_error(config)

static func get_difficulty_config(difficulty_level: int) -> Dictionary:
	return {
		"min_size": 10 + difficulty_level * 8,
		"max_size": 15 + difficulty_level * 8,
		"min_moves": difficulty_level * 5 + 6,
		"max_moves": (difficulty_level + 1) * 5 + 8,
		"max_attempts": 1000,
		"difficulty": difficulty_level
	}

func _get_valid_config(difficulty: String) -> Dictionary:
	"""{} if the difficulty does not exist"""
	var level = difficulty.to_int()
	if level < 1 or level > 5:
		GlobalVariables.d_error("The difficulty must be between 1 and 5", "MAP_GENERATION")
		return {}
	return get_difficulty_config(level)

func _generation_error(config: Dictionary) -> int:
	if config.is_empty():
		return -1
	if not is_closing:
		GlobalVariables.d_error("No valid map after " + str(config.max_attempts) + " attempts", "MAP_GENERATION")
	return -104

func _try_attempts(map_name: String, config: Dictionary, count: int) -> bool:
	"""Up to count random maps, each with its own size. True once one needs the right number of moves and is saved"""
	var positions = [0, 0, 0, 0]
	
	for i in count:
		if is_closing:
			return false
		attempts += 1
		if attempts % 100 == 0:
			GlobalVariables.d_debug("Attempt " + str(attempts) + "/" + str(config.max_attempts) + "...", "MAP_GENERATION")
		
		var width = randi_range(config.min_size, config.max_size)
		var height = randi_range(config.min_size, config.max_size)
		var map = MapGeneration.generate_single_map(width, height, config.difficulty, positions)
		var result = MapPathfinding.calculate_min_moves_and_path(map, positions[0], positions[1], positions[2], positions[3], config.max_moves)
		
		if result.min_moves >= config.min_moves and result.min_moves <= config.max_moves:
			MapIO.save_map_to_file(map_name, map, config.difficulty, result, width, height)
			GlobalVariables.d_info("Valid map found after " + str(attempts) + " attempts", "MAP_GENERATION")
			GlobalVariables.d_info("Minimum moves: " + str(result.min_moves) + " (at least " + str(config.min_moves) + " required)", "MAP_GENERATION")
			return true
	return false
