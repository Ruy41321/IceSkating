extends SceneTree
# Maps of the dedicated server with the backend simulated (fake_maps_api.gd): the reserve fills up, no match of a
# long session has to wait for a generation, an API failure stops the filling and does not stop the match.
# Usage: Godot --headless --path srcs --script res://tests/integration/run_map_reserve_validation.gd
# Exit code 0 = passed. Autoloads are reached through root because this script is compiled before they exist.

var failures := 0
var api: Node
var maps: Node

func _initialize() -> void:
	process_frame.connect(run, CONNECT_ONE_SHOT)

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func filled() -> void:
	while maps._filling_reserve:
		await process_frame

func run() -> void:
	api = root.get_node("GameAPI")
	maps = root.get_node("MapManager")
	api.set_script(load("res://tests/integration/fake_maps_api.gd"))
	var files := DirAccess.get_files_at("user://maps").size()

	api.names_refused = 2
	maps.fill_reserve()
	maps.fill_reserve()  # Already running: ignored
	await filled()
	check(api.maps.size() == 10 and api.calls == 12, "10 maps ready, taken names replaced: %d maps, %d calls" % [api.maps.size(), api.calls])
	check(DirAccess.get_files_at("user://maps").size() == files, "no file left behind")
	check(api.maps.values().all(func(map): return map.min_moves >= 11 and map.min_moves <= 18 and "".join(map.grid).count("E") == 1),
		"stored with their moves and grid")

	var waited := 0
	for i in 15:
		var known: int = api.maps.size()
		var map: Dictionary = await maps.get_online_map(1, 2, "1", 11)
		if map.id > known:
			waited += 1
		api.completed[map.id] = true
		await create_timer(0.3).timeout  # The match
	check(waited == 0, "15 matches in a row, none waits for a generation: %d" % waited)
	await filled()
	await maps.fill_reserve()
	check(api.maps.size() - api.completed.size() == 10, "the reserve is full again: %d" % (api.maps.size() - api.completed.size()))

	for id in api.maps:
		api.completed[id] = true
	api.broken = true
	var emergency: Dictionary = await maps.get_online_map(1, 2, "1", 11)
	check(emergency.id == -1 and emergency.grid.size() > 3, "API down and no map ready: generated on the spot, not saved")
	await filled()
	api.broken = false
	await maps.fill_reserve()
	check(api.maps.size() - api.completed.size() == 10, "filled once the API is back")
	print("MAP RESERVE VALIDATION TEST: ", "OK" if failures == 0 else "FAILED")
	quit(1 if failures > 0 else 0)
