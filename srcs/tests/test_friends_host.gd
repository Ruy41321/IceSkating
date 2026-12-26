extends RefCounted
# Room logic in friends-host mode (listen server inside the client), without network: the host is
# peer 1 of an OfflineMultiplayerPeer, so its "call_local" RPCs to itself run in-process exactly as
# they do on a real EOS peer. Also covers room codes and CLI argument parsing. Run through tests/run_tests.gd.

const CODE = "ABC234"
const GRID = ["MMMMMM", "MGGGGM", "MGIGEM", "MMMMMM"]  # Spawn (2,2); moving right ends on the exit (4,2)

class PositionProbe:
	# Stands in for a player node in LevelManager.player_list and records the position fixes
	var my_id: int
	var fixes: Array = []
	func _init(id: int): my_id = id
	func sync_player_position(_id: int, pos: Vector2) -> void: fixes.append(pos)
	func sync_player_movement(_id: int, _direction: Vector2) -> void: pass

var failures := 0

func run() -> int:
	test_room_codes()
	test_cmdline_values()
	await test_host_plays_in_process()
	await test_host_difficulty()
	return failures

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", message)

func test_host_difficulty() -> void:
	"""The host's difficulty choice reaches the room logic; the friend reads it from the lobby attribute"""
	ClientManager.host_friends_room(OfflineMultiplayerPeer.new(), CODE, "Host", "hard")
	var room: Room = ServerManager.rooms.get(CODE)
	check(room != null and room.fixed_difficulty == "hard", "room keeps the host's difficulty")
	if room:
		check(await LevelManager.get_online_difficulty(room) == "5", "hard rooms generate difficulty 5 maps")
		room.fixed_difficulty = "easy"
		check(await LevelManager.get_online_difficulty(room) in ["1", "2"], "easy rooms generate difficulty 1-2 maps")
		room.fixed_difficulty = ""
		room.maps_completed = 0
		check(await LevelManager.get_online_difficulty(room) == "1", "rising starts at difficulty 1")
		check(await LevelManager.get_online_difficulty(room, 2) == "2", "two wins later it is 2")
		var targets := [0, 1, 2, 4, 20, 39, 90].map(func(wins):
			room.maps_completed = wins
			return LevelManager.get_target_moves(room, {0: "1", 1: "1", 2: "2", 4: "2"}.get(wins, "5")))
		check(targets == [11, 18, 16, 23, 31, 38, 38], "Career: longer maps with every level of a difficulty: %s" % [targets])
		room.is_ranked_mode = true
		check(LevelManager.get_target_moves(room, "5") == 0, "Ranked: any length")
		room.is_ranked_mode = false
	ClientManager.quit_connection()
	for value in FriendsSession.DIFFICULTIES:
		check(FriendsSession.difficulty_from_name(FriendsSession.difficulty_name(value)) == value, "lobby attribute round trip: '%s'" % value)
	check(FriendsSession.difficulty_from_name("") == "" and FriendsSession.difficulty_from_name("bogus") == "", "missing or unknown attribute = rising")
	check(FriendsSession.PROTOCOL_VERSION == "3", "protocol version bumped for the reconnection")

func test_room_codes() -> void:
	for i in 50:
		var code = RoomCode.generate()
		check(RoomCode.is_valid(code), "generated code is valid: " + code)
	check(RoomCode.normalize(" abc-234 ") == "ABC234", "codes are normalized (case, spaces, dashes)")
	check(not RoomCode.is_valid("ABC23"), "too short code is invalid")
	check(not RoomCode.is_valid("ABC0O1"), "look-alike characters are invalid")

func test_cmdline_values() -> void:
	var args = ["--headless", "--max-players=8", "--server", "--websocket-port=7005"]
	check(ServerManager.find_arg_value(args, "websocket-port", "1") == "7005", "port found in any position")
	check(ServerManager.find_arg_value(args, "max-players", "1") == "8", "max players found in any position")
	check(ServerManager.find_arg_value(args, "missing", "42") == "42", "default when missing")

func test_host_plays_in_process() -> void:
	var tree: SceneTree = Engine.get_main_loop()
	ClientManager.host_friends_room(OfflineMultiplayerPeer.new(), CODE, "Host")
	check(ServerManager.is_friends_host() and ClientManager.is_friends_session, "friends host mode active")
	var room: Room = ServerManager.rooms.get(CODE)
	check(room != null and room.peers_id == [1] and room.host_peer_id == 1, "the host owns room " + CODE)
	check(room != null and not room.saves_progress, "friends rooms do not save progress")
	check(ServerManager.authenticated_peers.has(1), "the host is authenticated without an account")
	if room == null:
		ClientManager.quit_connection()
		return

	# Only the host's room exists in friends mode: matchmaking keywords are refused
	ServerManager.join_room.rpc_id(1, "quick_join")
	check(ServerManager.waiting_peer == -1 and ServerManager.rooms.size() == 1, "quick_join refused in friends mode")

	# The host map is generated locally, without the API
	var map = await MapManager.generate_local_map("1")
	check(map.get("id", 0) == -1 and map.get("grid", []).size() > 3, "local map generated: " + str(map))

	# Play: the host's own RPCs to peer 1 run locally (sender = 1)
	room.map_grid = GRID.duplicate()
	room.map_grid_backup = GRID.duplicate()
	room.match_state = Room.MatchState.ONGOING
	var probe = PositionProbe.new(1)
	LevelManager.player_list.append(probe)
	ServerManager.notify_player_spawn.rpc_id(1, CODE)
	check(1 in room.player_spawned and room.players_pos.get(1) == Vector2(2, 2), "host spawned on the 'I' tile")

	var maps_before = room.maps_completed
	ServerManager.get_client_input.rpc_id(1, CODE, Vector2.RIGHT)
	var deadline = Time.get_ticks_msec() + 5000
	while probe.fixes.is_empty() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	check(probe.fixes == [Vector2(4, 2)], "host move fixed locally on the exit: " + str(probe.fixes))
	# Reaching the exit ends the match (LevelManager has no end-game panel here: it logs an error, expected)
	check(room.match_state == Room.MatchState.FINISHED, "match won on the exit")
	check(room.maps_completed == maps_before + 1, "the room difficulty progresses on a win")
	check(ClientManager.friends_levels_completed == 1, "the session counts the won level")

	LevelManager.wipe_player_list()
	ClientManager.quit_connection()
	check(not ServerManager.is_server() and ServerManager.rooms.is_empty(), "leaving stops hosting and drops the room")
	check(tree.root.multiplayer.multiplayer_peer == null or tree.root.multiplayer.multiplayer_peer is OfflineMultiplayerPeer, "peer closed")
