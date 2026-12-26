extends RefCounted
# Rules of a match on the server: end of match, Ranked lives (server and client copy), quick join, conveyors,
# parallel map generation. Uses the in-process friends host (see test_friends_host.gd) as "server and client".
# Errors about the missing end-game panel and the missing scene to reload are expected here.
# Run through tests/run_tests.gd.

const CODE = "ABC234"
const GRID = ["MMMMMM", "MGGGGM", "MGIGEM", "MMMMMM"]  # Spawn (2,2); moving right ends on the exit (4,2)
const CONVEYOR_GRID = ["MMMMMMM", "MI1GGTM", "MGMGGGM", "MMMMMMM"]  # Right of the spawn: a conveyor to the right, ending on (5,1)

class PositionProbe:
	var my_id: int
	var fixes: Array = []
	func _init(id: int): my_id = id
	func sync_player_position(_id: int, pos: Vector2) -> void: fixes.append(pos)
	func sync_player_movement(_id: int, _direction: Vector2) -> void: pass

var failures := 0
var tree: SceneTree = Engine.get_main_loop()
var room: Room
var probe: PositionProbe

func run() -> int:
	await test_match_ends_once()
	await test_move_of_an_older_match()
	test_ranked_lives()
	test_quick_join_twice()
	await test_conveyors()
	await test_parallel_generation()
	return failures

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", message)

func start_match(grid: Array) -> void:
	ClientManager.host_friends_room(OfflineMultiplayerPeer.new(), CODE, "Host")
	room = ServerManager.rooms[CODE]
	room.maps_completed = 0
	room.map_grid = grid.duplicate()
	room.map_grid_backup = grid.duplicate()
	room.match_state = Room.MatchState.ONGOING
	spawn()

func spawn() -> void:
	LevelManager.wipe_player_list()
	probe = PositionProbe.new(1)
	LevelManager.player_list.append(probe)
	ServerManager.notify_player_spawn.rpc_id(1, CODE)

func stop_match() -> void:
	LevelManager.wipe_player_list()
	ClientManager.quit_connection()

func move(direction: Vector2) -> void:
	ServerManager.get_client_input.rpc_id(1, CODE, direction)

func wait_for_fixes(count: int, seconds: float) -> void:
	var deadline = Time.get_ticks_msec() + int(seconds * 1000)
	while probe.fixes.size() < count and Time.get_ticks_msec() < deadline:
		await tree.process_frame

func test_match_ends_once() -> void:
	start_match(GRID)
	move(Vector2.RIGHT)
	await wait_for_fixes(1, 5.0)
	check(room.match_state == Room.MatchState.FINISHED and room.maps_completed == 1, "match won on the exit")
	move(Vector2.LEFT)
	check(room.players_state[1] == Room.PlayerState.IDLE and room.players_pos[1] == Vector2(4, 2), "no move after the match ended")
	# A partner still sliding when the match ended arrives now: the win must not count twice
	room.peers_id.append(1)
	ServerManager.handle_player_arrive(room, 1, Vector2(1, 2), Vector2.LEFT, room.match_number)
	ServerManager.handle_end_game(CODE, true)
	ServerManager.handle_end_game(CODE, false)
	check(room.maps_completed == 1 and ClientManager.friends_levels_completed == 1, "a match is won only once")
	stop_match()

func test_move_of_an_older_match() -> void:
	start_match(GRID)
	move(Vector2.RIGHT)
	ServerManager.retry_level.rpc_id(1, CODE)  # Restarted while sliding
	spawn()
	await tree.create_timer(1.5).timeout
	check(room.players_pos[1] == Vector2(2, 2) and room.match_state == Room.MatchState.ONGOING and probe.fixes.is_empty(),
		"a move of the previous match does not reach the new one: " + str(room.players_pos))
	stop_match()

func test_ranked_lives() -> void:
	start_match(GRID)
	room.is_ranked_mode = true
	LevelManager.is_ranked_mode = true
	LevelManager.reset_bonus_life_for_new_level()
	var expect = func(lives: int, streak: int, message: String):
		check(room.bonus_life_amount == lives and LevelManager.bonus_life_amount == lives and room.match_completion_strike == streak,
			"%s: expected %d lives and streak %d, server %d / client %d lives, streak %d" % [message, lives, streak,
			room.bonus_life_amount, LevelManager.bonus_life_amount, room.match_completion_strike])
	var retry = func(): ServerManager.retry_level.rpc_id(1, CODE)

	ServerManager.handle_end_game(CODE, false)
	ServerManager.continue_next_level.rpc_id(1, CODE)
	check(room.match_state == Room.MatchState.FINISHED, "a lost map cannot be skipped")
	expect.call(1, 0, "lost")
	retry.call()
	expect.call(0, 0, "retry after a loss uses the bonus life")
	ServerManager.handle_end_game(CODE, true)
	expect.call(1, 1, "won")
	retry.call()
	expect.call(1, 1, "replaying a won map is free")
	ServerManager.handle_end_game(CODE, false)
	retry.call()
	expect.call(1, 1, "losing the replay is free")
	ServerManager.handle_end_game(CODE, true)
	expect.call(1, 1, "winning the replay does not grow the streak")

	# Next level (as continue_next_level and start_game do), then two losses in a row
	room.is_current_map_completed = false
	room.reset_bonus_life_for_new_level()
	LevelManager.reset_bonus_life_for_new_level()
	room.match_state = Room.MatchState.ONGOING
	retry.call()
	expect.call(0, 1, "restarting a map not won yet uses the bonus life")
	retry.call()
	expect.call(0, 0, "without lives the streak is lost")
	LevelManager.is_ranked_mode = false
	LevelManager.reset_bonus_life_for_new_level()
	stop_match()

func test_quick_join_twice() -> void:
	start_match(GRID)
	ServerManager._handle_quick_join(1)
	ServerManager._handle_quick_join(1)
	check(ServerManager.waiting_peer == 1 and ServerManager.rooms.size() == 1, "a peer asking twice is not paired with itself")
	stop_match()

func test_conveyors() -> void:
	start_match(CONVEYOR_GRID)
	move(Vector2.RIGHT)
	await wait_for_fixes(1, 5.0)
	check(probe.fixes == [Vector2(2, 1)], "stopped on the conveyor: " + str(probe.fixes))
	move(Vector2.LEFT)  # Trying to leave the other way
	await wait_for_fixes(2, 5.0)
	check(probe.fixes.back() == Vector2(5, 1), "a conveyor cannot be left in another direction: " + str(probe.fixes))
	move(Vector2.LEFT)
	await wait_for_fixes(3, 5.0)
	check(probe.fixes.back() == Vector2(2, 1), "back on the conveyor: " + str(probe.fixes))
	await wait_for_fixes(4, ServerManager.CONVEYOR_PUSH_DELAY + 3.0)  # No input: the server pushes
	check(probe.fixes.size() == 4 and probe.fixes.back() == Vector2(5, 1), "an idle player is pushed by the server: " + str(probe.fixes))
	check(ServerManager.get_conveyor_push(room, Vector2(1, 1)) == Vector2.ZERO, "no push outside conveyors")
	room.map_grid = ["MMMM", "MI1M", "MMMM"]
	check(ServerManager.get_conveyor_push(room, Vector2(2, 1)) == Vector2.ZERO, "no push against a wall")
	stop_match()

func test_parallel_generation() -> void:
	"""Different difficulties at the same time, plus two requests for the same file"""
	var results := {}
	var jobs := [["test_parallel_a", "1"], ["test_parallel_b", "4"], ["test_parallel_c", "2"], ["test_parallel_a", "3"]]
	for i in jobs.size():
		var generate = func(): results[i] = await MapManager.generate_map_threaded(jobs[i][0], jobs[i][1])
		generate.call()
	check(MapManager.maps_in_generation.size() == 3, "three maps generated at the same time")
	await MapManager.wait_for_generation("test_parallel_a")
	check(results.has(0) and results.has(3), "waiting for a map waits for the last request of it")
	var deadline = Time.get_ticks_msec() + 120000
	while results.size() < jobs.size() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	check(results == {0: 0, 1: 0, 2: 0, 3: 0}, "every generation succeeds: " + str(results))
	for expected in [["test_parallel_a", 3], ["test_parallel_b", 4], ["test_parallel_c", 2]]:
		var path: String = "user://maps/" + expected[0] + ".map"
		var map := MapManager.get_map_data(path)
		var min_moves: int = expected[1] * 5 + 6  # Map_gen.get_difficulty_config
		check(map.get("difficulty") == expected[1] and map.min_moves >= min_moves and map.min_moves <= min_moves + 7,
			"%s has its own difficulty and length: %s" % [expected[0], [map.get("difficulty"), map.get("min_moves")]])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(MapManager.maps_in_generation.is_empty(), "nothing left running")
