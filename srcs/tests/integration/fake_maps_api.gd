extends "res://global_script/game_api.gd"
# GameAPI replacement for run_map_reserve_validation.gd: the map routes of the backend, in memory.
# Only difficulty 1 is needed: the others look full.

var maps := {}  # id -> {name, min_moves, grid}
var completed := {}  # id -> true, by whom does not matter here
var broken := false
var names_refused := 0
var calls := 0

func _ready() -> void:
	pass

func get_uncompleted_map(_difficulty: int, _user_id1: int, _user_id2: int, _target_moves: int) -> Dictionary:
	await get_tree().process_frame
	for id in maps:
		if not completed.has(id):
			return {"grid": maps[id].grid, "name": maps[id].name, "id": id}
	return {}

func get_map_reserve() -> Array:
	await get_tree().process_frame
	return [] if broken else [maps.size() - completed.size(), 10, 10, 10, 12]

func create_map(map_name: String, _difficulty: int, min_moves: int, grid: Array) -> Dictionary:
	await get_tree().process_frame
	calls += 1
	if broken:
		return {"success": false, "error": "down", "name_taken": false}
	if names_refused > 0:
		names_refused -= 1
		return {"success": false, "error": "taken", "name_taken": true}
	maps[maps.size() + 1] = {"name": map_name, "min_moves": min_moves, "grid": grid}
	return {"success": true, "map_id": maps.size()}

func update_map_stats(_map_name: String, _incr_played: bool, _incr_completed: bool) -> Dictionary:
	return {"success": true, "data": {}, "error": ""}
