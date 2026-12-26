class_name MapIO

# === SAVING ===

static func save_map_to_file(filename: String, map: Array, difficulty: int, result: MapPathfinding.PathResult, width: int, height: int) -> bool:
    var full_path = _prepare_save_path(filename)
    if full_path.is_empty():
        return false
    
    var file = FileAccess.open(full_path, FileAccess.WRITE)
    if file == null:
        GlobalVariables.d_error("Cannot create the file " + str(full_path), "MAP_IO")
        return false
    
    _write_file_content(file, map, difficulty, result, width, height)
    file.close()
    
    GlobalVariables.d_info("Map saved in: " + str(full_path), "MAP_IO")
    return true

static func _prepare_save_path(filename: String) -> String:
    var maps_dir = "user://maps/"
    var full_path = maps_dir + filename
    
    if not full_path.ends_with(".map"):
        full_path += ".map"
    
    if not _ensure_directory_exists(maps_dir):
        return ""
    
    return full_path

static func _ensure_directory_exists(maps_dir: String) -> bool:
    if DirAccess.dir_exists_absolute(maps_dir):
        return true
    
    var dir = DirAccess.open("user://")
    if dir == null:
        GlobalVariables.d_error("Cannot open the directory user://", "FILE_SYSTEM")
        return false
    
    var error = dir.make_dir("maps")
    if error == OK:
        GlobalVariables.d_info("Folder maps/ created in: " + str(ProjectSettings.globalize_path(maps_dir)), "FILE_SYSTEM")
        return true
    else:
        GlobalVariables.d_error("Cannot create the folder maps/: " + str(error), "FILE_SYSTEM")
        return false

static func _write_file_content(file: FileAccess, map: Array, difficulty: int, result: MapPathfinding.PathResult, width: int, height: int):
    # Header for people: MapManager.get_map_data skips every line that starts with # (it was in Italian until 2026)
    file.store_line("# Map generated with difficulty: " + str(difficulty))
    file.store_line(_get_terrain_description(difficulty))
    file.store_line("# Minimum moves needed (direction changes): " + str(result.min_moves))
    file.store_line("# Total moves in the sequence: " + str(result.full_path.size()))
    file.store_line(_build_move_sequence(result.full_path))
    
    # Metadata
    file.store_line("width=" + str(width))
    file.store_line("height=" + str(height))
    file.store_line("difficulty=" + str(difficulty))
    file.store_line("min_moves=" + str(result.min_moves))
    file.store_line("total_moves=" + str(result.full_path.size()))
    file.store_line("")
    
    # Map grid
    for y in range(height):
        var line = ""
        for x in range(width):
            line += map[y][x]
        file.store_line(line)

static func _get_terrain_description(difficulty: int) -> String:
    # Same thresholds as MapGeneration.add_fragile_ice, add_conveyor_belts and add_deadly_holes
    var desc = "# Terrain: M=Wall, G=Ice, T=Ground, I=Entrance, E=Exit"
    
    if difficulty >= 2:
        desc += ", D=Fragile ice (breaks after 1 crossing)"
    if difficulty >= 3:
        desc += ", 1234=Conveyor belts (1=right, 2=left, 3=down, 4=up)"
    if difficulty >= 4:
        desc += ", B=Hole (deadly)"
    
    return desc

static func _build_move_sequence(path: Array) -> String:
    var sequence_str = "# Full sequence: "
    
    for i in range(path.size()):
        if i > 0:
            sequence_str += " -> "
        sequence_str += MapConstants.direction_to_string(path[i])
    
    return sequence_str
