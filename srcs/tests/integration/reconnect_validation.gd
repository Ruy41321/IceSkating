extends Node
# Integration test for the reconnection in friends mode, with the real ClientManager and the real level in two
# processes over a local WebSocket (everything above MultiplayerPeer is the same as over EOS).
# The friend's connection drops twice during a match: the first time it comes back and must find the level as it
# was; the second time it stays away and the host gives up. Finally a player leaving on purpose is told at once.
#   godot --headless --path srcs --script res://tests/integration/run_reconnect_validation.gd
# Exit code 0 = passed. Role -- --role=guest is used internally.

const PORT = 7103
const URL = "ws://localhost:7103"
const CODE = "TEST23"
const GUEST_STATE = "user://reconnect_guest_state.txt"  # Written by the guest, read by the host
const ORDER = "user://reconnect_order.txt"  # Written by the host, read by the guest

var failures := 0
var guest_pid := -1

func _ready() -> void:
	if "--role=guest" in OS.get_cmdline_user_args():
		await run_guest()
	else:
		await run_host()

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func wait_for(condition: Callable, timeout: float) -> bool:
	var deadline = Time.get_ticks_msec() + int(timeout * 1000)
	while not condition.call():
		if Time.get_ticks_msec() >= deadline:
			return false
		await get_tree().process_frame
	return true

func write(path: String, value: Variant) -> void:
	var file = FileAccess.open(path + ".tmp", FileAccess.WRITE)
	file.store_string(var_to_str(value))
	file.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".tmp"), ProjectSettings.globalize_path(path))

func take(path: String, timeout: float) -> Variant:
	"""Wait for a file, read and delete it"""
	if not await wait_for(func(): return FileAccess.file_exists(path), timeout):
		return null
	var value = str_to_var(FileAccess.get_file_as_string(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return value

func player(id: int) -> PlayerOnline:
	for candidate in LevelManager.player_list:
		if candidate.my_id == id:
			return candidate
	return null

func scene_name() -> String:
	return str(get_tree().current_scene.name) if get_tree().current_scene else ""

#region HOST

func run_host() -> void:
	for path in [GUEST_STATE, ORDER]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var peer = WebSocketMultiplayerPeer.new()
	check(peer.create_server(PORT) == OK, "host listening")
	ClientManager.host_friends_room(peer, CODE, "Host", "easy")
	guest_pid = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/integration/run_reconnect_validation.gd", "--", "--role=guest"])
	var ready = await wait_for(func(): return LevelManager.player_list.size() == 2 and ServerManager.rooms[CODE].player_spawned.size() == 2, 40.0)
	check(ready, "both players in the level")
	if ready:
		await play()
	if OS.is_process_running(guest_pid):
		OS.kill(guest_pid)
	print("RECONNECT VALIDATION TEST: ", "OK" if failures == 0 else "FAILED (" + str(failures) + ")")
	get_tree().quit(1 if failures > 0 else 0)

func play() -> void:
	var room: Room = ServerManager.rooms[CODE]
	var old_guest: int = room.peers_id[1]
	write(ORDER, "move")
	await take(GUEST_STATE, 15.0)
	var guest_position: Vector2 = room.players_pos[old_guest]
	check(guest_position != Vector2(room.get_spawn_position()), "the friend moved to " + str(guest_position))

	# Break a tile: the friend must find the hole, and the original grid for a retry
	var original: Array = room.map_grid_backup.duplicate()
	var hole = Vector2i(-1, -1)
	for y in room.map_grid.size():
		var x = room.map_grid[y].find("G")
		if x != -1:
			hole = Vector2i(x, y)
			break
	room.map_grid[hole.y][hole.x] = "B"
	# Ground next to the friend, or on some random maps they would have no move to do after coming back
	for direction in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		var cell = Vector2i(guest_position + direction)
		var is_inside = cell.x > 0 and cell.y > 0 and cell.x < room.map_grid[0].length() - 1 and cell.y < room.map_grid.size() - 1
		if is_inside and cell != hole and not room.map_grid[cell.y][cell.x] in ["I", "E"]:
			room.map_grid[cell.y][cell.x] = "T"
			break
	ClientManager.friends_levels_completed = 3

	write(ORDER, "drop")
	check(await wait_for(func(): return FriendsSession.link_lost, 10.0), "the host notices the drop and waits")
	check(scene_name() == "LevelOnline" and room.absent_peer == old_guest and FriendsSession._link_panel != null, "room and level kept, panel shown")
	check(not player(1).should_process_input(), "the host cannot play alone meanwhile")
	check(await wait_for(func(): return not FriendsSession.link_lost, 30.0), "the friend came back")
	var new_guest: int = room.peers_id[1]
	check(new_guest != old_guest and room.players_pos.get(new_guest) == guest_position and room.absent_peer == 0, "same place in the room: " + str(room.players_pos))
	check(player(new_guest) != null and player(old_guest) == null and LevelManager.player_list.size() == 2, "the host's level has the friend under the new id")
	check(player(1).should_process_input(), "the host can play again")
	var state = await take(GUEST_STATE, 10.0)
	check(state != null and state.positions.get(new_guest) == guest_position and state.positions.get(1) == room.players_pos[1], "the friend sees both players in place: " + str(state.positions if state else null))
	check(state != null and state.grid == room.map_grid and state.original == original, "the friend has the hole, and the original map for a retry")
	check(state != null and state.levels == 3 and state.moves == 1 and state.can_play, "levels, moves and input restored: %s" % [[state.levels, state.moves, state.can_play] if state else null])

	# The friend can move again and the host sees it
	write(ORDER, "move")
	await take(GUEST_STATE, 15.0)
	check(room.players_pos[new_guest] != guest_position and player(new_guest).current_grid_position == room.players_pos[new_guest], "the friend moves again: " + str(room.players_pos[new_guest]))

	# Lost match while the friend is away: they must find the end of match
	write(ORDER, "drop")
	await wait_for(func(): return FriendsSession.link_lost, 10.0)
	ServerManager.handle_end_game(CODE, false)
	await wait_for(func(): return not FriendsSession.link_lost, 30.0)
	state = await take(GUEST_STATE, 10.0)
	check(state != null and state.is_over and not state.has_won, "the friend finds the match lost")

	# A player who had already fallen into a hole comes back as a spectator of the partner
	get_tree().current_scene.restore_players({1: Vector2(-1, -1), room.peers_id[1]: guest_position})
	var partner := player(room.peers_id[1])
	check(not player(1).visible and not player(1).cam.enabled and partner.cam.enabled and not player(1).should_process_input(),
		"a fallen player watches the partner")

	# Next: the friend stays away and the host gives up
	write(ORDER, "drop for good")
	await wait_for(func(): return FriendsSession.link_lost, 10.0)
	FriendsSession.reconnect_seconds_left = 1.0
	check(await wait_for(func(): return scene_name() == "StartMenu", 10.0), "the host gives up and goes back to the menu: " + scene_name())
	check(not ServerManager.is_server() and not FriendsSession.link_lost and FriendsSession._link_panel == null, "nothing left of the session")
	state = await take(GUEST_STATE, 10.0)
	check(state == "gave up", "the friend gives up too: " + str(state))

	await leave_on_purpose()

func leave_on_purpose() -> void:
	var peer = WebSocketMultiplayerPeer.new()
	await wait_for(func(): return peer.create_server(PORT) == OK, 5.0)
	ClientManager.host_friends_room(peer, CODE, "Host", "easy")
	write(ORDER, "join")
	check(await wait_for(func(): return LevelManager.player_list.size() == 2 and ServerManager.rooms[CODE].player_spawned.size() == 2, 40.0), "a new match")
	write(ORDER, "leave")
	var left = await wait_for(func(): return scene_name() == "StartMenu", 5.0)
	check(left and not FriendsSession.link_lost, "the friend leaves on purpose: the host is told at once")

#endregion

#region GUEST

func join() -> void:
	FriendsSession.player_name = "Guest"
	FriendsSession.make_client_peer = func() -> MultiplayerPeer:
		var client = WebSocketMultiplayerPeer.new()
		return client if client.create_client(URL) == OK else null
	ClientManager.join_friends_room(FriendsSession.make_client_peer.call(), CODE)

func run_guest() -> void:
	join()
	while true:
		var order = await take(ORDER, 60.0)
		match order:
			"move":
				await move_somewhere()
				write(GUEST_STATE, "moved")
			"drop":
				await drop()
				var back = await wait_for(func(): return not FriendsSession.link_lost, 30.0)
				write(GUEST_STATE, describe() if back else null)
			"drop for good":
				FriendsSession.make_client_peer = func(): return null
				await drop()
				FriendsSession.reconnect_seconds_left = 1.0
				var menu = await wait_for(func(): return scene_name() == "StartMenu", 10.0)
				write(GUEST_STATE, "gave up" if menu else "still in " + scene_name())
			"join":
				join()
			"leave":
				ClientManager.handle_exit()
			_:
				get_tree().quit()
				return

func drop() -> void:
	"""What the client sees when the network goes away: the transport closes without a goodbye"""
	multiplayer.multiplayer_peer.close()
	ClientManager._on_server_disconnected()

func describe() -> Dictionary:
	var me := player(ClientManager.my_peer_id)
	var positions := {}
	for candidate in LevelManager.player_list:
		positions[candidate.my_id] = candidate.current_grid_position
	return {"positions": positions, "grid": MapManager.map_grid, "original": MapManager.map_grid_backup,
		"levels": ClientManager.friends_levels_completed, "moves": LevelManager.current_moves_count, "can_play": me.should_process_input(),
		"is_over": LevelManager.option_panel.is_match_over, "has_won": LevelManager.option_panel.has_win}

func move_somewhere() -> void:
	"""Play one move with a real input event, avoiding exits, holes, fragile ice and conveyors"""
	await wait_for(func(): return player(ClientManager.my_peer_id) != null and player(ClientManager.my_peer_id).should_process_input(), 10.0)
	var me := player(ClientManager.my_peer_id)
	var room = Room.new()
	room.map_grid = MapManager.map_grid
	for action in {"ui_right": Vector2.RIGHT, "ui_left": Vector2.LEFT, "ui_down": Vector2.DOWN, "ui_up": Vector2.UP}:
		var direction: Vector2 = {"ui_right": Vector2.RIGHT, "ui_left": Vector2.LEFT, "ui_down": Vector2.DOWN, "ui_up": Vector2.UP}[action]
		var target = ServerManager.move_player(room, 99, direction, me.current_grid_position)
		if target != me.current_grid_position and room.map_grid[target.y][target.x] in ["G", "T"]:
			var event = InputEventAction.new()
			event.action = action
			event.pressed = true
			Input.parse_input_event(event)
			await wait_for(func(): return me.current_grid_position == target and me.is_server_synced, 10.0)
			return

#endregion
