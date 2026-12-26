extends Node
# Integration test for the authoritative server (S1 input validation, S2 server-side spawn).
# Starts a local server process and a partner client process, then plays as the room host over a
# real WebSocket connection. Run from the repository root:
#   godot --headless --path srcs --script res://tests/integration/run_server_validation.gd
# Exit code 0 = passed. The partner role (-- --role=partner) is used internally.
# (run_server_validation.gd adds this node once the autoloads exist.)

const PORT = 7101
const URL = "ws://localhost:7101/ws"  # The /ws path is the one used behind the TLS proxy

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
	run()

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func wait_for(condition: Callable, timeout: float) -> bool:
	var elapsed = 0.0
	while not condition.call():
		if elapsed >= timeout:
			return false
		await wait(0.1)
		elapsed += 0.1
	return true

func spawn_godot(args: Array) -> void:
	var pid = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://")] + args)
	child_pids.append(pid)

func connect_client() -> bool:
	ClientManager.set_script(load("res://tests/integration/stub_client_manager.gd"))
	LevelManager.use_local_server = true
	var peer = WebSocketMultiplayerPeer.new()
	if peer.create_client(URL) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	# connection_established (inherited handler) sends authenticate_peer
	return await wait_for(func(): return ClientManager.find_event("auth_ok") != null, 10.0)

func run() -> void:
	if "--role=partner" in OS.get_cmdline_user_args():
		await run_partner()
	else:
		await run_host()

func run_partner() -> void:
	if not await connect_client():
		get_tree().quit(1)
		return
	ServerManager.join_room.rpc_id(1, "quick_join")
	await wait_for(func(): return ClientManager.find_event("start_game") != null, 60.0)
	ServerManager.notify_player_spawn.rpc_id(1, ClientManager.current_room_id)
	ServerManager.share_player_skin.rpc_id(1, ClientManager.current_room_id, "girl")
	ServerManager.share_player_skin.rpc_id(1, ClientManager.current_room_id, "dragon")  # Unknown: must be dropped
	# Stay connected until the host test kills this process

func run_host() -> void:
	spawn_godot(["--script", "res://tests/integration/local_server.gd", "--", "--port=%d" % PORT])
	await wait(3.0)
	check(await connect_client(), "connected and authenticated on " + URL)
	ServerManager.join_room.rpc_id(1, "quick_join")
	await wait_for(func(): return ClientManager.find_event("waiting") != null, 5.0)
	spawn_godot(["--script", "res://tests/integration/run_server_validation.gd", "--", "--role=partner"])

	var started = await wait_for(func(): return ClientManager.find_event("start_game") != null, 60.0)
	check(started, "co-op match started")
	if started:
		await play_match()
	finish()

func play_match() -> void:
	var start_event = ClientManager.find_event("start_game")
	var grid: Array = start_event[1]
	var peers: Array = start_event[2]
	var me = multiplayer.get_unique_id()
	var partner = peers[0] if peers[0] != me else peers[1]
	var room_id = ClientManager.current_room_id
	var probe = PositionProbe.new(me)
	LevelManager.player_list.append(probe)

	var local_room = Room.new()
	local_room.map_grid = grid
	var spawn = local_room.get_spawn_position()
	check(spawn != Vector2i(-1, -1), "map has a spawn tile at " + str(spawn))

	# S2: the partner spawn is announced with the server-side spawn tile
	await wait_for(func(): return ClientManager.find_event("spawn") != null, 5.0)
	var spawn_event = ClientManager.find_event("spawn")
	check(spawn_event != null and spawn_event[1] == partner and spawn_event[2] == spawn, "partner spawn notified at the map spawn: " + str(spawn_event))
	check(await wait_for(func(): return ClientManager.peer_skins.get(partner) == "girl", 5.0), "partner skin relayed, unknown skin dropped: " + str(ClientManager.peer_skins))

	# Find a direction that actually moves, simulating it on a local copy of the room
	local_room.players_pos = {me: Vector2(spawn), partner: Vector2(spawn)}
	var direction = Vector2.ZERO
	var expected = Vector2(spawn)
	for candidate in ServerManager.VALID_DIRECTIONS:
		var final_pos = ServerManager.move_player(local_room, me, candidate, Vector2(spawn))
		if final_pos != Vector2(spawn):
			direction = candidate
			expected = final_pos
			break
	check(direction != Vector2.ZERO, "found a direction that moves from the spawn")

	# Input before spawning is ignored
	ServerManager.get_client_input.rpc_id(1, room_id, direction)
	await wait(1.0)
	check(probe.fixes.is_empty(), "input before spawning ignored")

	ServerManager.notify_player_spawn.rpc_id(1, room_id)
	await wait(0.5)

	# S1: invalid directions are ignored (the old code answered (0,0) at once and could freeze later)
	for bad in [Vector2.ZERO, Vector2(5, 0), Vector2(1, 1), Vector2(0.5, 0), Vector2(-1, -1)]:
		ServerManager.get_client_input.rpc_id(1, room_id, bad)
	await wait(1.0)
	check(probe.fixes.is_empty(), "invalid directions ignored")

	ServerManager.get_client_input.rpc_id(1, room_id, direction)
	var moved = await wait_for(func(): return probe.fixes.size() >= 1, 10.0)
	check(moved and probe.fixes[0] == expected, "valid move %s from %s ends at %s (server: %s)" % [direction, spawn, expected, probe.fixes])

	# The server is still responsive: move back the opposite way
	if moved:
		ServerManager.get_client_input.rpc_id(1, room_id, -direction)
		check(await wait_for(func(): return probe.fixes.size() >= 2, 10.0), "server still answers after the invalid inputs")

func finish() -> void:
	for pid in child_pids:
		OS.kill(pid)
	print("SERVER VALIDATION TEST: ", "OK" if failures == 0 else "FAILED (" + str(failures) + ")")
	get_tree().quit(1 if failures > 0 else 0)
