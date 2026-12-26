extends Node
# Live test of "Play with a friend" through Epic Online Services: two game instances on this PC.
# The host (this process) logs in with this device's Device ID, creates the lobby with a room code, renews its login
# and listens on EOSGMultiplayerPeer; the guest (child process, -- --role=guest --eos-instance=2: own
# EOS cache and a new Device ID, i.e. a second EOS user) finds the lobby by code, joins it, connects
# P2P and plays one move each; its connection drops and it comes back. Then a wrong code and the host leaving are checked.
# Needs Internet, the EOSG extension (tools/install_eosg.sh, then --import once) and
# srcs/eos_credentials.cfg. Run from the repository root:
#   godot --headless --path srcs --script res://tests/integration/run_eos_p2p_validation.gd
# Exit code 0 = passed.

const CODE_FILE = "user://eos_test_code.txt"
const GUEST_RESULT = "user://eos_test_guest_result.txt"

class PositionProbe:
	var my_id: int
	var fixes: Array = []
	func _init(id: int): my_id = id
	func sync_player_position(_id: int, pos: Vector2) -> void: fixes.append(pos)
	func sync_player_movement(_id: int, _direction: Vector2) -> void: pass

var failures := 0
var child_pid := -1
var errors: Array = []  # FriendsSession.failed messages

func _ready() -> void:
	ClientManager.set_script(load("res://tests/integration/stub_client_manager.gd"))
	FriendsSession.failed.connect(func(message): errors.append(message))
	if "--role=guest" in OS.get_cmdline_user_args():
		await run_guest()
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

func first_moving_direction(grid: Array, from: Vector2i, occupied: Dictionary) -> Array:
	var room = Room.new()
	room.map_grid = grid
	room.players_pos = occupied
	for direction in ServerManager.VALID_DIRECTIONS:
		var final_pos = ServerManager.move_player(room, 99, direction, Vector2(from))
		if final_pos != Vector2(from):
			return [direction, final_pos]
	return [Vector2.ZERO, Vector2(from)]

func write_file(path: String, text: String) -> void:
	var file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

#region HOST (the test)

func run_host() -> void:
	for path in [CODE_FILE, GUEST_RESULT]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(FriendsSession.is_available(), "EOS extension and credentials available")
	if not FriendsSession.is_available():
		await finish()
		return

	var started_at = Time.get_ticks_msec()
	FriendsSession.player_name = "Host"
	await FriendsSession.host_room("medium")
	check(FriendsSession.state == FriendsSession.State.HOSTING, "room hosted (%d ms), code %s, errors %s" % [Time.get_ticks_msec() - started_at, FriendsSession.room_code, errors])
	if FriendsSession.state != FriendsSession.State.HOSTING:
		await finish()
		return
	await check_login_renewal()
	write_file(CODE_FILE, FriendsSession.room_code)

	child_pid = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/integration/run_eos_p2p_validation.gd", "--", "--role=guest", "--eos-instance=2"])
	started_at = Time.get_ticks_msec()
	var started = await wait_for(func(): return ClientManager.find_event("start_game") != null, 90.0)
	check(started, "guest joined over EOS P2P and the match started (%d ms after launching the guest)" % (Time.get_ticks_msec() - started_at))
	if started:
		await play_as_host()

	# The host leaves: the guest must be told
	FriendsSession.leave()
	check(FriendsSession.state == FriendsSession.State.IDLE and not ServerManager.is_server(), "host left the room")
	var done = await wait_for(func(): return FileAccess.file_exists(GUEST_RESULT), 60.0)
	check(done and FileAccess.get_file_as_string(GUEST_RESULT) == "ok", "guest: " + (FileAccess.get_file_as_string(GUEST_RESULT) if done else "(no result)"))
	finish()

func check_login_renewal() -> void:
	"""EOS warns shortly before the login's hour is over: the same user logs in again and the room stays open.
	Before the guest starts: its new Device ID replaces the one of this PC, so a later renewal would change user"""
	var eos: EosService = FriendsSession._eos
	var renewals: Array = []
	Signal(eos.ieos, "connect_interface_login_callback").connect(func(data): renewals.append(data), CONNECT_ONE_SHOT)
	Signal(eos.ieos, "connect_interface_auth_expiration").emit({"local_user_id": eos.product_user_id})
	check(await wait_for(func(): return not renewals.is_empty(), 20.0) and renewals[0].result_code == EosService.RESULT_SUCCESS
		and renewals[0].local_user_id == eos.product_user_id and eos.is_logged_in(), "login renewed with the room open: %s" % [renewals])

func play_as_host() -> void:
	var start_event = ClientManager.find_event("start_game")
	var grid: Array = start_event[1]
	var guest = start_event[2][1]
	var probe = PositionProbe.new(1)
	var guest_probe = PositionProbe.new(guest)
	LevelManager.player_list.append(probe)
	LevelManager.player_list.append(guest_probe)
	ServerManager.notify_player_spawn.rpc_id(1, FriendsSession.room_code)
	check(await wait_for(func(): return ClientManager.find_event("spawn") != null, 15.0), "guest spawn received over P2P")

	var spawn = Room.new()
	spawn.map_grid = grid
	var spawn_pos = spawn.get_spawn_position()
	var move = first_moving_direction(grid, spawn_pos, {guest: Vector2(spawn_pos)})
	ServerManager.get_client_input.rpc_id(1, FriendsSession.room_code, move[0])
	check(await wait_for(func(): return not probe.fixes.is_empty(), 10.0) and probe.fixes[0] == move[1], "host move ends at %s: %s" % [move[1], probe.fixes])
	var sent_at = Time.get_ticks_msec()
	check(await wait_for(func(): return not guest_probe.fixes.is_empty(), 20.0), "guest move received over P2P: %s (%d ms)" % [guest_probe.fixes, Time.get_ticks_msec() - sent_at])

	# The guest's connection drops and comes back. EOS sometimes loses the message that tells the host: then it
	# notices only when the guest's first attempt is given up, and the second one succeeds
	check(await wait_for(func(): return FriendsSession.link_lost, 45.0), "drop noticed, the guest's place is kept")
	var room: Room = ServerManager.rooms.get(FriendsSession.room_code)
	var place = room.players_pos.get(guest) if room else null  # (-1, -1) if its move ended in a hole
	sent_at = Time.get_ticks_msec()
	var back = await wait_for(func(): return not FriendsSession.link_lost, 60.0)
	check(back and room != null and room.peers_id[1] != guest and room.players_pos.get(room.peers_id[1]) == place,
		"guest back in its place over P2P (%d ms): %s" % [Time.get_ticks_msec() - sent_at, room.players_pos if room else null])

func finish() -> void:
	await wait(1.0)  # Let the lobby destruction reach EOS
	if child_pid > 0 and OS.is_process_running(child_pid):
		OS.kill(child_pid)
	print("EOS P2P VALIDATION TEST: ", "OK" if failures == 0 else "FAILED (" + str(failures) + ")")
	get_tree().quit(1 if failures > 0 else 0)

#endregion

#region GUEST (child process, second EOS user)

func run_guest() -> void:
	var problems = []
	var code = FileAccess.get_file_as_string(CODE_FILE)
	FriendsSession.player_name = "Guest"

	# A wrong code is reported as "room not found"
	await FriendsSession.join_room("ZZZZ22" if code != "ZZZZ22" else "ZZZZ23")
	if errors.is_empty() or not errors[0].contains("ZZZZ2"):
		problems.append("wrong code not reported: " + str(errors))
	if FriendsSession.state != FriendsSession.State.IDLE:
		problems.append("not idle after a wrong code")

	await FriendsSession.join_room(code.to_lower())  # Codes are case-insensitive
	if FriendsSession.difficulty != "medium":
		problems.append("the host's difficulty did not reach the guest: '%s'" % FriendsSession.difficulty)
	if not await wait_for(func(): return ClientManager.find_event("start_game") != null, 60.0):
		problems.append("no start_game (state %s, errors %s, events %s)" % [FriendsSession.state, errors, ClientManager.events])
	else:
		var start_event = ClientManager.find_event("start_game")
		ServerManager.notify_player_spawn.rpc_id(1, code)
		await wait(1.0)
		var room = Room.new()
		room.map_grid = start_event[1]
		var spawn_pos = room.get_spawn_position()
		ServerManager.get_client_input.rpc_id(1, code, first_moving_direction(start_event[1], spawn_pos, {1: Vector2(spawn_pos)})[0])
		await wait(6.0)  # Let the move end
		ClientManager.events.clear()
		multiplayer.multiplayer_peer.close()  # A drop: no goodbye
		ClientManager._on_server_disconnected()
		if await wait_for(func(): return ClientManager.find_event("start_game") != null, 60.0):
			ServerManager.notify_player_spawn.rpc_id(1, code)
			if not await wait_for(func(): return not FriendsSession.link_lost, 20.0):
				problems.append("match not restored after the drop")
		else:
			problems.append("not reconnected: " + str(ClientManager.events))
		if not await wait_for(func(): return ClientManager.find_event("left") != null, 45.0):
			problems.append("host leaving not reported")
		elif ClientManager.find_event("left")[1] != "friends_host_left":
			problems.append("wrong message: " + str(ClientManager.find_event("left")))
	write_file(GUEST_RESULT, "ok" if problems.is_empty() else "; ".join(problems))
	FriendsSession.leave()
	await wait(1.0)
	get_tree().quit()

#endregion
