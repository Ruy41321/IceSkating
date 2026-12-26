extends Node
# Integration test for friends mode (host-authoritative listen server) over a real connection.
# The host runs the room logic inside its own client (ServerManager FRIENDS_HOST) and a guest process
# joins with the room code; a third process tries to join the full room. The transport is a local
# WebSocket peer standing in for the EOS P2P peer: everything above MultiplayerPeer is identical.
# (The EOS transport itself is covered by eos_p2p_validation.gd.) Run from the repository root:
#   godot --headless --path srcs --script res://tests/integration/run_friends_validation.gd
# Exit code 0 = passed. Roles -- --role=guest / --role=intruder are used internally.

const PORT = 7102
const URL = "ws://localhost:7102"
const CODE = "TEST23"
const GUEST_RESULT = "user://friends_guest_result.txt"

class PositionProbe:
	# Stands in for a player node in LevelManager.player_list and records the server fixes
	var my_id: int
	var fixes: Array = []
	func _init(id: int): my_id = id
	func sync_player_position(_id: int, pos: Vector2) -> void: fixes.append(pos)
	func sync_player_movement(_id: int, _direction: Vector2) -> void: pass

var failures := 0
var child_pids: Array = []

func _ready() -> void:
	var args = OS.get_cmdline_user_args()
	ClientManager.set_script(load("res://tests/integration/stub_client_manager.gd"))
	if "--role=guest" in args:
		await run_guest()
	elif "--role=intruder" in args:
		await run_intruder()
	else:
		await run_host()

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func wait_for(condition: Callable, timeout: float) -> bool:
	var deadline = Time.get_ticks_msec() + int(timeout * 1000)
	while not condition.call():
		if Time.get_ticks_msec() >= deadline:
			return false
		await wait(0.1)
	return true

func spawn_role(role: String) -> void:
	var args = ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/integration/run_friends_validation.gd", "--", "--role=" + role]
	child_pids.append(OS.create_process(OS.get_executable_path(), args))

func first_moving_direction(grid: Array, from: Vector2i, occupied: Dictionary) -> Array:
	"""[direction, final cell] of the first valid move that leaves from, simulated on a local room"""
	var room = Room.new()
	room.map_grid = grid
	room.players_pos = occupied
	for direction in ServerManager.VALID_DIRECTIONS:
		var final_pos = ServerManager.move_player(room, 99, direction, Vector2(from))
		if final_pos != Vector2(from):
			return [direction, final_pos]
	return [Vector2.ZERO, Vector2(from)]

#region HOST (the test)

func run_host() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GUEST_RESULT))
	var peer = WebSocketMultiplayerPeer.new()
	check(peer.create_server(PORT) == OK, "host listening on port %d" % PORT)
	ClientManager.host_friends_room(peer, CODE, "Host")
	check(ServerManager.is_friends_host() and ServerManager.rooms.has(CODE), "hosting room " + CODE)

	spawn_role("guest")
	var started = await wait_for(func(): return ClientManager.find_event("start_game") != null, 60.0)
	check(started, "match started when the guest joined with the code")
	if started:
		await play_as_host()
	finish()

func play_as_host() -> void:
	var start_event = ClientManager.find_event("start_game")
	var grid: Array = start_event[1]
	var peers: Array = start_event[2]
	check(peers.size() == 2 and peers[0] == 1 and start_event[3] == 1, "host is peer 1 and room host: " + str(peers))
	var guest = peers[1]
	check(ServerManager.authenticated_peers.get(guest, {}).get("username") == "Guest", "guest authenticated by name, no account")

	# A third player cannot join the full room
	spawn_role("intruder")
	await wait(4.0)
	check(Array(multiplayer.get_peers()) == [guest], "intruder refused, only the guest stays connected: " + str(multiplayer.get_peers()))
	check(ServerManager.rooms[CODE].peers_id == [1, guest], "room unchanged by the intruder")

	var probe = PositionProbe.new(1)
	var guest_probe = PositionProbe.new(guest)
	LevelManager.player_list.append(probe)
	LevelManager.player_list.append(guest_probe)
	ServerManager.notify_player_spawn.rpc_id(1, CODE)  # Runs locally: the host is peer 1
	check(await wait_for(func(): return ClientManager.find_event("spawn") != null, 10.0), "guest spawn received by the host")

	var spawn = Room.new()
	spawn.map_grid = grid
	var spawn_pos = spawn.get_spawn_position()
	var move = first_moving_direction(grid, spawn_pos, {guest: Vector2(spawn_pos)})
	ServerManager.get_client_input.rpc_id(1, CODE, move[0])
	check(await wait_for(func(): return not probe.fixes.is_empty(), 10.0) and probe.fixes[0] == move[1],
		"host move %s ends at %s (fixes: %s)" % [move[0], move[1], probe.fixes])
	check(await wait_for(func(): return not guest_probe.fixes.is_empty(), 15.0), "guest move simulated by the host: " + str(guest_probe.fixes))

	await check_next_levels()

	# The host leaves: the guest must be told the room was closed
	ClientManager.quit_connection()
	check(not ServerManager.is_server(), "host stopped hosting")
	var guest_done = await wait_for(func(): return FileAccess.file_exists(GUEST_RESULT), 10.0)
	var guest_result = FileAccess.get_file_as_string(GUEST_RESULT) if guest_done else "(no result)"
	check(guest_result == "ok", "guest: " + guest_result)

func check_next_levels() -> void:
	"""The next map is generated during the match, and the rising difficulty follows the wins"""
	var room: Room = ServerManager.rooms[CODE]
	for level in [2, 3]:
		check(await wait_for(func(): return not room.next_map.is_empty(), 20.0), "map of level %d ready during the match" % level)
		var next_grid: Array = room.next_map.get("grid", [])
		if room.match_state == Room.MatchState.ONGOING:
			ServerManager.handle_end_game(CODE, true)
		ServerManager.continue_next_level.rpc_id(1, CODE)
		await wait(0.2)
		check(room.match_state == Room.MatchState.ONGOING and room.map_grid == next_grid, "level %d starts at once with it" % level)
	check(room.maps_completed == 2 and room.map_grid.size() >= 26, "after 2 wins the map is of difficulty 2: %d wins, %d rows" % [room.maps_completed, room.map_grid.size()])

func finish() -> void:
	for pid in child_pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	print("FRIENDS VALIDATION TEST: ", "OK" if failures == 0 else "FAILED (" + str(failures) + ")")
	get_tree().quit(1 if failures > 0 else 0)

#endregion

#region GUEST AND INTRUDER (child processes)

func connect_as_guest() -> void:
	FriendsSession.player_name = "Guest"
	var peer = WebSocketMultiplayerPeer.new()
	peer.create_client(URL)
	ClientManager.join_friends_room(peer, CODE)

func run_guest() -> void:
	var problems = []
	connect_as_guest()
	if not await wait_for(func(): return ClientManager.find_event("start_game") != null, 30.0):
		problems.append("no start_game")
	else:
		var start_event = ClientManager.find_event("start_game")
		ServerManager.notify_player_spawn.rpc_id(1, CODE)
		await wait(8.0)  # Move after the host has checked the intruder and made its own move
		var room = Room.new()
		room.map_grid = start_event[1]
		var spawn_pos = room.get_spawn_position()
		var move = first_moving_direction(start_event[1], spawn_pos, {1: Vector2(spawn_pos)})
		ServerManager.get_client_input.rpc_id(1, CODE, move[0])
		if not await wait_for(func(): return ClientManager.find_event("left") != null, 30.0):
			problems.append("host leaving not reported")
		elif ClientManager.find_event("left")[1] != "friends_host_left":
			problems.append("wrong message: " + str(ClientManager.find_event("left")))
	var file = FileAccess.open(GUEST_RESULT, FileAccess.WRITE)
	file.store_string("ok" if problems.is_empty() else ", ".join(problems))
	file.close()
	get_tree().quit()

func run_intruder() -> void:
	FriendsSession.player_name = "Intruder"
	var peer = WebSocketMultiplayerPeer.new()
	peer.create_client(URL)
	ClientManager.join_friends_room(peer, CODE)
	await wait(10.0)  # Refused by the host; killed by the test at the end anyway
	get_tree().quit()

#endregion
