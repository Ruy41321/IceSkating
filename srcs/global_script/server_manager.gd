extends Node
# Authoritative room logic (rooms, matchmaking, movement simulation, end of match).
# Runs in two modes on the same code:
# - DEDICATED: headless server (--server) on WebSocket, logged-in players, progress saved through the API.
# - FRIENDS_HOST: inside the host's game client (listen server) on an EOS P2P peer, one friend, no
#   account, maps generated locally, nothing saved. The host is peer 1 and also a player: every RPC
#   between ServerManager and ClientManager/LevelManager is "call_local", so rpc_id(1, ...) from the
#   host runs locally (with get_remote_sender_id() == 1) instead of going over the network.

#region SERVER CONFIGURATION

enum Mode { OFF, DEDICATED, FRIENDS_HOST }

const SERVER_MAX_FPS = 30  # Dedicated server main loop cap: an uncapped headless loop burns a CPU core while idle
const FRIENDS_MAX_REMOTE_PEERS = 1  # Friends mode: the host plus one friend

# Version of the RPCs between ServerManager and ClientManager / LevelManager. The dedicated server tells it to
# every client as a raw packet, which arrives whatever the RPCs are: see ClientManager._on_peer_packet.
# Bump it when they change (tests/test_versions.gd fails otherwise) and redeploy the game server.
const PROTOCOL_VERSION = 1
const VERSION_PACKET_PREFIX = "ICE_SKATING_PROTOCOL:"

var MAX_PLAYERS: int = 32  # Dedicated server: maximum connected peers (--max-players=N)
var SERVER_PORT: int = 7001  # Dedicated server: WebSocket port (--websocket-port=N)

#endregion

#region SERVER STATE

var mode: Mode = Mode.OFF
var authenticated_peers: Dictionary = {}
var rooms: Dictionary = {}  # Dictionary of Room objects, key = room_id
const VALID_DIRECTIONS = [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]  # Only moves a client may request
const CONVEYOR_DIRECTIONS = {"1": Vector2.RIGHT, "2": Vector2.LEFT, "3": Vector2.DOWN, "4": Vector2.UP}
const CONVEYOR_PUSH_DELAY = 2.0  # Seconds a client has to send its conveyor move before the server makes it
var waiting_peer: int = -1

#endregion

#region INITIALIZATION

func _ready() -> void:
	if "--server" in OS.get_cmdline_args():
		SERVER_PORT = int(get_cmdline_value("websocket-port", str(SERVER_PORT)))
		MAX_PLAYERS = int(get_cmdline_value("max-players", str(MAX_PLAYERS)))
		start_dedicated_server()

static func get_cmdline_value(name: String, default_value: String) -> String:
	"""Value of a --name=value argument, in any position (engine or user arguments)"""
	return find_arg_value(OS.get_cmdline_args() + OS.get_cmdline_user_args(), name, default_value)

static func find_arg_value(args: Array, name: String, default_value: String) -> String:
	for arg in args:
		if arg.begins_with("--" + name + "="):
			return arg.trim_prefix("--" + name + "=")
	return default_value

func is_server() -> bool:
	"""True when this instance runs the room logic (dedicated server or friends host)"""
	return mode != Mode.OFF

func is_friends_host() -> bool:
	return mode == Mode.FRIENDS_HOST

#endregion

#region SERVER SETUP

func start_dedicated_server() -> void:
	"""Start the dedicated WebSocket server"""
	var peer = WebSocketMultiplayerPeer.new()
	if peer.create_server(SERVER_PORT) != OK:
		push_error("Failed to start dedicated server")
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.DEDICATED
	Engine.max_fps = SERVER_MAX_FPS
	GlobalVariables.d_info("websocket server started on port %d (max %d players)" % [SERVER_PORT, MAX_PLAYERS], "SERVER")
	setup_multiplayer_signals()
	MapManager.fill_reserve.call_deferred()  # Once every autoload is ready

func start_friends_host(peer: MultiplayerPeer, room_id: String, host_name: String, difficulty: String = "") -> void:
	"""Host a friends room in this client: the local player is peer 1 and owns room room_id.
	difficulty: "easy" / "medium" / "hard", or "" to grow with the levels won (FriendsSession.DIFFICULTIES)"""
	multiplayer.multiplayer_peer = peer
	mode = Mode.FRIENDS_HOST
	setup_multiplayer_signals()
	authenticated_peers[1] = {"username": host_name, "user_id": -1, "best_score": 0, "maps_completed": 0}
	var room = create_new_room(room_id, 1)
	room.saves_progress = false
	room.fixed_difficulty = difficulty
	room.players_id.append(-1)
	rooms[room_id] = room
	GlobalVariables.d_info("Friends room hosted: " + room_id, "ROOM_MANAGEMENT")

func stop_friends_host() -> void:
	"""Drop all friends-mode state (the peer itself is closed by ClientManager.quit_connection)"""
	if mode != Mode.FRIENDS_HOST:
		return
	multiplayer.peer_connected.disconnect(_on_peer_connected)
	multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
	rooms.clear()
	authenticated_peers.clear()
	waiting_peer = -1
	mode = Mode.OFF

func setup_multiplayer_signals() -> void:
	"""Setup multiplayer connection signals"""
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

func _on_peer_connected(peer_id: int) -> void:
	"""Handle new peer connection, refusing it when the server is full"""
	GlobalVariables.d_info("Peer connected: " + str(peer_id), "NETWORK")
	if not is_friends_host():  # Friends mode compares the versions in the lobby, before connecting
		multiplayer.send_bytes((VERSION_PACKET_PREFIX + str(PROTOCOL_VERSION)).to_utf8_buffer(), peer_id)
	var max_remote_peers = FRIENDS_MAX_REMOTE_PEERS if is_friends_host() else MAX_PLAYERS
	if multiplayer.get_peers().size() > max_remote_peers:
		GlobalVariables.d_warning("Server full, refusing peer " + str(peer_id), "NETWORK")
		ClientManager.server_full.rpc_id(peer_id)
		# Give the RPC time to leave before closing the connection
		get_tree().create_timer(1.0).timeout.connect(func():
			if multiplayer.multiplayer_peer and peer_id in multiplayer.get_peers():
				multiplayer.multiplayer_peer.disconnect_peer(peer_id))
		return
	ClientManager.connection_established.rpc_id(peer_id)

#endregion

#region AUTHENTICATION

@rpc("any_peer", "call_local")
func authenticate_peer(auth_token: String, username: String) -> void:
	"""Authenticate a peer using auth token and username"""
	var sender = multiplayer.get_remote_sender_id()
	
	# No account: local testing and friends mode
	if LevelManager.use_local_server or is_friends_host():
		handle_local_authentication(sender, username)
		return
	
	# Check if peer is already authenticated
	if is_peer_already_authenticated(sender):
		return
	
	# Check if username is already in use
	if is_username_in_use(sender, username):
		return

	GlobalVariables.d_debug("Verifying token for peer: " + str(sender) + " user: " + username, "AUTHENTICATION")
	
	# Verify token with external API
	var verification_result = await GameAPI.verify_token(auth_token)
	
	# Things may have changed meanwhile. A peer that left must not be registered: its username would stay "in use"
	if not sender in multiplayer.get_peers() or is_peer_already_authenticated(sender) or is_username_in_use(sender, username):
		return
	
	# Handle verification result
	if is_verification_successful(verification_result):
		_handle_successful_verification(sender, username, verification_result.data.user)
	else:
		_handle_failed_verification(sender, verification_result.error)

func handle_local_authentication(sender: int, username: String) -> void:
	"""Handle authentication for local testing environment"""
	authenticated_peers[sender] = {
		"username": username,
		"user_id": -1,  # Placeholder for testing
		"best_score": 0,
		"maps_completed": 0
	}
	ClientManager.authentication_successfull.rpc_id(sender, authenticated_peers[sender])

func is_peer_already_authenticated(sender: int) -> bool:
	"""Check if peer is already authenticated"""
	if authenticated_peers.has(sender):
		GlobalVariables.d_warning("Peer: " + str(sender) + " already authenticated", "AUTHENTICATION")
		return true
	return false

func is_username_in_use(sender: int, username: String) -> bool:
	"""Check if username is already being used by another peer"""
	for peer in authenticated_peers:
		if username == authenticated_peers[peer].username:
			GlobalVariables.d_warning("Username already in use: " + username, "AUTHENTICATION")
			ClientManager.account_already_in_use.rpc_id(sender)
			return true
	return false

func is_verification_successful(verification_result: Dictionary) -> bool:
	"""Check if token verification was successful"""
	return verification_result.success and verification_result.data.has("valid") and verification_result.data.valid

#endregion

#region AUTHENTICATION HELPERS

func _handle_successful_verification(sender: int, username: String, user_data: Dictionary) -> void:
	"""Handle successful token verification"""
	# Verify username matches token data
	if user_data.username == username:
		_authenticate_user_successfully(sender, username, user_data)
	else:
		GlobalVariables.d_error("Username mismatch for peer " + str(sender) + " - token: " + user_data.username + " claimed: " + username, "AUTHENTICATION")
		ClientManager.authentication_failed.rpc_id(sender, "Username mismatch")

func _authenticate_user_successfully(sender: int, username: String, user_data: Dictionary) -> void:
	"""Complete user authentication successfully"""
	GlobalVariables.d_info("Peer: " + str(sender) + " authenticated as " + username, "AUTHENTICATION")
	authenticated_peers[sender] = {
		"username": username,
		"user_id": user_data.id,
		"best_score": user_data.bestScore,
		"maps_completed": user_data.mapsCompleted
	}
	ClientManager.authentication_successfull.rpc_id(sender, user_data)

func _handle_failed_verification(sender: int, error: String) -> void:
	"""Handle failed token verification"""
	GlobalVariables.d_error("Token verification failed for peer " + str(sender) + " - Error: " + error, "AUTHENTICATION")
	
	# Distinguish between network errors and invalid tokens
	if _is_network_error(error):
		_handle_network_error(sender)
	else:
		_handle_invalid_token(sender)

func _is_network_error(error: String) -> bool:
	"""Determine if error is network/timeout related"""
	return error.find("Timeout") != -1 or error.find("connect") != -1

func _handle_network_error(sender: int) -> void:
	"""Handle network/timeout errors from API server"""
	GlobalVariables.d_warning("API server offline, fallback authentication for peer " + str(sender), "AUTHENTICATION")
	ClientManager.authentication_failed.rpc_id(sender, "Authentication server temporarily unavailable")

func _handle_invalid_token(sender: int) -> void:
	"""Handle actually invalid tokens"""
	ClientManager.authentication_failed.rpc_id(sender, "Invalid token")

#endregion

#region ROOM MANAGEMENT

@rpc("any_peer", "call_local")
func join_room(room_id: String) -> void:
	"""Handle peer request to join a room"""
	var sender = multiplayer.get_remote_sender_id()
	
	# Verify authentication
	if not authenticated_peers.has(sender):
		GlobalVariables.d_error("Peer " + str(sender) + " not authenticated", "AUTHENTICATION")
		ClientManager.authentication_failed.rpc_id(sender, "Not authenticated")
		return
	
	# Friends mode: the only room is the host's one
	if is_friends_host() and not rooms.has(room_id):
		ClientManager.room_not_found.rpc_id(sender, room_id)
		return

	# Route to appropriate room handler
	match room_id:
		"ranked":
			await _handle_create_single_player_room(sender, true)
		"single_player":
			await _handle_create_single_player_room(sender)
		"new_private":
			_handle_create_private_room(sender)
		"quick_join":
			await _handle_quick_join(sender)
		_:
			# Try to join existing private room
			if rooms.has(room_id):
				await _handle_join_existing_private_room(room_id, sender)
			else:
				GlobalVariables.d_error("Private room not found: " + room_id, "ROOM_MANAGEMENT")
				ClientManager.room_not_found.rpc_id(sender, room_id)

#endregion

#region PEER DISCONNECTION

func _on_peer_disconnected(peer_id: int) -> void:
	"""Handle peer disconnection and cleanup"""
	GlobalVariables.d_info("Server: Peer disconnected: " + str(peer_id), "NETWORK")
	if is_friends_host() and keep_place_of_friend(peer_id):
		return

	cleanup_peer_authentication(peer_id)
	cleanup_waiting_peer(peer_id)
	cleanup_peer_room(peer_id)

func keep_place_of_friend(peer_id: int) -> bool:
	"""Friends mode: the friend's connection dropped during a match. Keep the room until they are back
	(FriendsSession gives up after a while). False when there is no match to come back to"""
	for room in rooms.values():
		if peer_id in room.peers_id and FriendsSession.match_started:
			authenticated_peers.erase(peer_id)
			room.absent_peer = peer_id
			room.rejoining_peer = 0
			FriendsSession.wait_for_friend()
			return true
	return false

func give_up_absent_friend() -> void:
	"""Friends mode: the friend did not come back in time"""
	for room in rooms.values():
		if room.absent_peer != 0:
			cleanup_peer_room(room.absent_peer)
			return

func cleanup_peer_authentication(peer_id: int) -> void:
	"""Remove peer from authenticated peers"""
	authenticated_peers.erase(peer_id)

func cleanup_waiting_peer(peer_id: int) -> void:
	"""Clear waiting peer if it matches the disconnected peer"""
	if waiting_peer == peer_id:
		waiting_peer = -1

func cleanup_peer_room(peer_id: int) -> void:
	"""Remove peer from room and handle room cleanup"""
	var room_to_remove = null
	var other_peer = -1

	# Find room containing the disconnected peer
	for room_id in rooms:
		var room = rooms[room_id]
		if peer_id in room.peers_id:
			# Find other peer in the room
			for other_peer_id in room.peers_id:
				if other_peer_id != peer_id:
					other_peer = other_peer_id
			room_to_remove = room_id
			break
	
	# Notify other peer if present (multiplayer only)
	if other_peer != -1:
		ClientManager.peer_disconnected.rpc_id(other_peer, peer_id)
	
	# Remove room (both single player and multiplayer)
	if room_to_remove != null:
		rooms.erase(room_to_remove)
		GlobalVariables.d_info("Room removed after disconnection: " + room_to_remove, "ROOM_MANAGEMENT")

#endregion

#region UTILITY FUNCTIONS

func generate_room_id() -> String:
	"""Generate a unique room ID"""
	var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890"
	var id = ""
		
	while id == "" || rooms.has(id):
		id = ""
		for i in range(6):
			id += chars[randi() % chars.length()]
	return id

#endregion

#region ROOM MANAGEMENT

func _handle_create_single_player_room(sender: int, is_ranked: bool = false) -> void:
	"""Create and start single player room"""
	var room_id = generate_room_id()
	var new_room = create_new_room(room_id, sender, is_ranked)
	new_room.players_id.append(authenticated_peers[sender].get("user_id", -1))
	rooms[room_id] = new_room
	
	GlobalVariables.d_info("Single player room created: " + room_id + " for peer: " + str(sender), "ROOM_MANAGEMENT")
	await _load_map_and_start_single_player_game(new_room, room_id)
	
func _handle_create_private_room(sender: int) -> void:
	"""Create new private room"""
	var room_id = generate_room_id()
	var new_room = create_new_room(room_id, sender)
	new_room.players_id.append(authenticated_peers[sender].get("user_id", -1))
	rooms[room_id] = new_room
	
	GlobalVariables.d_info("Private room created: " + room_id, "ROOM_MANAGEMENT")
	ClientManager.room_created.rpc_id(sender, room_id)

func _handle_quick_join(sender: int) -> void:
	"""Handle quick join for public rooms"""
	if waiting_peer == -1 or waiting_peer == sender:
		# First player waiting (or asking again: never paired with itself)
		waiting_peer = sender
		GlobalVariables.d_debug("Peer " + str(sender) + " waiting for another player...", "ROOM_MANAGEMENT")
		ClientManager.waiting_for_opponent.rpc_id(sender)
	else:
		# Second player found - create room and start game
		var first_peer = waiting_peer
		waiting_peer = -1  # Before the map loads, or a third player would be paired with the same peer
		await _create_public_room_and_start_game(first_peer, sender)

func _create_public_room_and_start_game(player1: int, player2: int) -> String:
	"""Create public room and start game"""
	var room_id = generate_room_id()
	var new_room = create_new_room(room_id, player1)
	new_room.peers_id.append(player2)
	new_room.players_id.append(authenticated_peers[player1].get("user_id", -1))
	new_room.players_id.append(authenticated_peers[player2].get("user_id", -1))
	rooms[room_id] = new_room
	
	GlobalVariables.d_info("Room created: " + room_id + " with " + str(player1) + " and " + str(player2), "ROOM_MANAGEMENT")
	await _load_map_and_start_game(new_room, room_id)
	return room_id

func _handle_join_existing_private_room(room_id: String, sender: int) -> void:
	"""Handle joining existing private room"""
	var room = rooms[room_id]
	
	if room.absent_peer != 0:
		await _readmit_friend(room, sender)
		return
	
	# Check if room is full
	if room.peers_id.size() >= 2:
		GlobalVariables.d_warning("Room full: " + room_id, "ROOM_MANAGEMENT")
		ClientManager.room_full.rpc_id(sender, room_id)
		return
	
	# Check if peer is already in room
	if sender in room.peers_id:
		GlobalVariables.d_warning("Already in private room: " + room_id, "ROOM_MANAGEMENT")
		ClientManager.already_in_room.rpc_id(sender, room_id)
		return
	
	# Add peer to room
	room.peers_id.append(sender)
	room.players_id.append(authenticated_peers[sender].get("user_id", -1))
	GlobalVariables.d_info("Peer " + str(sender) + " joined private room: " + room_id, "ROOM_MANAGEMENT")
	
	# Load map and start game
	await _load_map_and_start_game(room, room_id)

func _readmit_friend(room: Room, sender: int) -> void:
	"""Friends mode: the friend is back. The level is sent as it is now; _restore_match does the rest once it is loaded"""
	var old_id = room.absent_peer
	await _wait_until_nobody_moves(room)  # The friend's last move may still be running
	if rooms.get(room.room_id) != room or room.absent_peer != old_id or not sender in multiplayer.get_peers():
		return
	room.readmit_peer(sender)
	FriendsSession.friend_is_back(old_id, sender)
	GlobalVariables.d_info("Friend back in room " + room.room_id, "ROOM_MANAGEMENT")
	if room.match_state != Room.MatchState.NOT_STARTED:  # Otherwise the next level is loading and starts for both
		ClientManager.start_game.rpc_id(sender, room.room_id, room.peers_id, room.host_peer_id, _grid_to_send(room))

func _restore_match(room: Room, sender: int) -> void:
	"""Friends mode: the friend who came back has loaded the level: send where everybody is"""
	if sender not in room.player_spawned:
		process_player_spawn(room, sender)  # The level started while they were away
	await _wait_until_nobody_moves(room)
	if rooms.get(room.room_id) != room or room.rejoining_peer != sender:
		return
	room.rejoining_peer = 0
	FriendsSession.restore_match.rpc_id(sender, room.players_pos, Room.pack_grid(room.map_grid_backup),
		ClientManager.friends_levels_completed, room.match_state == Room.MatchState.FINISHED, room.has_won)
	FriendsSession.friend_is_ready()

func _wait_until_nobody_moves(room: Room) -> void:
	while rooms.get(room.room_id) == room and Room.PlayerState.MOVING in room.players_state.values():
		await get_tree().process_frame

func create_new_room(room_id: String, host_peer_id: int, is_ranked: bool = false) -> Room:
	"""Create a new room instance with basic setup"""
	var new_room = Room.new()
	new_room.room_id = room_id
	new_room.host_peer_id = host_peer_id
	new_room.peers_id.append(host_peer_id)
	# Initialize ice_to_break for the host peer
	new_room.ice_to_break[host_peer_id] = []

	new_room.is_ranked_mode = is_ranked
	if new_room.is_ranked_mode:
		new_room.reset_bonus_life_for_new_level()
		GlobalVariables.d_info("Room created in ranked mode: " + room_id, "RANKED_SYSTEM")
	
	return new_room

#endregion

#region MAP LOADING AND GAME START

func _load_map_and_start_game(room: Room, room_id: String) -> void:
	"""Load map and start game for all peers in room"""
	if room.saves_progress:
		await room.set_maps_completed()  # From the database; a friends room counts its own wins
	var result = await _get_room_map(room)
	if not process_map_loading_result(room, room_id, result):
		return
	start_game_for_all_peers(room, room_id)
	if not room.saves_progress:
		_prepare_next_friends_map(room)  # In the background

func _load_map_and_start_single_player_game(room: Room, room_id: String) -> void:
	"""Load map and start single player game"""
	var result = await _get_room_map(room)
	if not process_map_loading_result(room, room_id, result):
		return
	start_single_player_game(room, room_id)

func _get_room_map(room: Room) -> Dictionary:
	"""Map for the room's next match: {grid, name, id}. Rooms that save progress get a map none of their
	players completed (from the API); friends rooms the one generated on this device during the last match"""
	if not room.saves_progress:
		await MapManager.wait_for_generation(MapManager.FRIENDS_MAP_NAME)
		var next_map = room.next_map
		room.next_map = {}
		return next_map if not next_map.is_empty() else await MapManager.generate_local_map(await LevelManager.get_online_difficulty(room))
	var difficulty = await LevelManager.get_online_difficulty(room)
	return await MapManager.get_online_map(room.players_id[0], room.players_id[-1], difficulty,  # Same user twice in single player
		LevelManager.get_target_moves(room, difficulty))

func _prepare_next_friends_map(room: Room) -> void:
	"""The next level comes only after a win: its difficulty is already known"""
	room.next_map = await MapManager.generate_local_map(await LevelManager.get_online_difficulty(room, 1))

func process_map_loading_result(room: Room, room_id: String, result: Dictionary) -> bool:
	"""Process map loading result and setup room data"""
	if rooms.get(room_id) != room:
		return false  # The room was closed while the map was loading
	if result.get("grid", []).is_empty():
		GlobalVariables.d_error("Error loading map for room: " + room_id, "MAP_GENERATION")
		notify_map_loading_failed(room)
		return false
	
	# Save map data to room
	room.map_name = result.name
	room.map_id = result.id
	room.map_grid = result.grid
	room.map_grid_backup = room.map_grid.duplicate()  # Backup for match reset
	return true

func notify_map_loading_failed(room: Room) -> void:
	"""Notify all peers in room that map loading failed"""
	for peer_id in room.connected_peers():
		ClientManager.map_loading_failed.rpc_id(peer_id)

func _grid_to_send(room: Room) -> Variant:
	"""The grid for start_game: compressed in friends mode (EOS P2P packet size limit, see Room.pack_grid);
	the dedicated server keeps sending the plain Array, so clients of any version understand it"""
	return Room.pack_grid(room.map_grid) if is_friends_host() else room.map_grid

func start_game_for_all_peers(room: Room, room_id: String) -> void:
	"""Start game for all peers in multiplayer room"""
	for peer_id in room.connected_peers():
		ClientManager.start_game.rpc_id(peer_id, room_id, room.peers_id, room.host_peer_id, _grid_to_send(room))
		# Initialize ice_to_break for each peer
		if not room.ice_to_break.has(peer_id):
			room.ice_to_break[peer_id] = []
	
	room.match_state = Room.MatchState.ONGOING
	handle_fake_win_condition(room_id)

func start_single_player_game(room: Room, room_id: String) -> void:
	"""Start single player game"""
	var peer_id = room.peers_id[0]
	ClientManager.start_game.rpc_id(peer_id, room_id, room.peers_id, room.host_peer_id, _grid_to_send(room))
	room.match_state = Room.MatchState.ONGOING
	GlobalVariables.d_info("Single player game started for room: " + room_id, "ROOM_MANAGEMENT")
	handle_fake_win_condition(room_id)

func handle_fake_win_condition(room_id: String) -> void:
	"""Handle fake win condition for testing"""
	if LevelManager.use_fake_wins:
		await get_tree().create_timer(3.0).timeout
		handle_end_game(room_id, true)

#endregion

#region GAME STATE MANAGEMENT
func handle_end_game(room_id: String, has_win: bool) -> void:
	"""Handle game end event"""
	if not rooms.has(room_id):
		GlobalVariables.d_error("Room not found for end game: " + room_id, "ROOM_MANAGEMENT")
		return

	var room = rooms[room_id]
	if room.match_state != Room.MatchState.ONGOING:
		return  # Already over: e.g. the partner was still sliding when the match ended
	room.match_state = Room.MatchState.FINISHED
	room.has_won = has_win

	if has_win:
		process_win_condition(room)
	var win_strike = room.match_completion_strike
	if not has_win and not room.is_current_map_completed and not room.can_use_bonus_life():
		win_strike = 0  # The streak ends (it is reset on retry); replaying a completed map never costs it
	# Notify all peers of game end
	for peer_id in room.connected_peers():
		ClientManager.handle_end_game.rpc_id(peer_id, has_win, win_strike)

func process_win_condition(room: Room) -> void:
	"""Process win condition and update completion data"""
	# Only increment strike and reset bonus life in ranked mode when map wasn't already completed
	if not room.is_current_map_completed and room.is_ranked_mode:
		room.match_completion_strike += 1
		# Reset bonus life for next level in ranked mode
		room.reset_bonus_life_for_new_level()
	
	# Always mark map as completed and increment maps_completed when winning
	room.is_current_map_completed = true
	room.maps_completed += 1
	
	if not room.saves_progress:
		return  # Friends mode: no account, nothing is saved

	# For single player, use same player ID for both parameters
	var player_1_id = room.players_id[0]
	var player_2_id = room.players_id[1] if room.players_id.size() > 1 else player_1_id
	
	# Always call API to update database - use appropriate endpoint for each mode
	if room.is_ranked_mode:
		GameAPI.handle_ranked_game_completion(
			room.map_name,
			room.map_id,
			player_1_id,
			player_2_id,
			true,
			room.match_completion_strike
		)
	else:
		# For normal mode, call regular completion endpoint (match_completion_strike defaults to 0)
		GameAPI.handle_game_completion(
			room.map_name,
			room.map_id,
			player_1_id,
			player_2_id,
			true
		)

func process_loss_condition(room: Room) -> void:
	"""Ranked: price of retrying the current map (the bonus life, then the streak)"""
	if room.is_current_map_completed:
		return  # Replaying a map already won is free
	if room.can_use_bonus_life():
		# Use bonus life in ranked mode
		room.use_bonus_life()
		GlobalVariables.d_info("Bonus life used, match_completion_strike preserved: " + str(room.match_completion_strike), "RANKED_SYSTEM")
		# Don't reset strike, player gets another chance
	else:
		# Reset strike if no bonus life available or not ranked mode
		room.match_completion_strike = 0
		GlobalVariables.d_debug("Match completion strike reset to 0", "GAME_STATE")

@rpc("any_peer", "call_local")
func retry_level(room_id: String) -> void:
	"""Handle level retry request"""
	var room: Room = rooms.get(room_id)
	if not validate_room_host_request(room, room_id):
		return
	if room.is_ranked_mode:
		process_loss_condition(room)
	room.clear_game_data()  # Clear game data for new match
	for peer_id in room.connected_peers():
		ClientManager.restart_match.rpc_id(peer_id)
	room.match_state = Room.MatchState.ONGOING
	handle_fake_win_condition(room_id)

@rpc("any_peer", "call_local")
func continue_next_level(room_id: String) -> void:
	"""Handle continue to next level request"""
	var room = rooms.get(room_id)

	if not validate_room_continue_request(room, room_id):
		return
		
	room.match_state = Room.MatchState.NOT_STARTED  # Until the next map is ready
	room.is_current_map_completed = false  # Reset for new level
	
	# Reset bonus life for new level in ranked mode
	if room.is_ranked_mode:
		room.reset_bonus_life_for_new_level()
	
	room.clear_game_data()  # Clear game data for new match
	
	if room.peers_id.size() == 1:
		await _load_map_and_start_single_player_game(room, room_id)
	else:
		await _load_map_and_start_game(room, room_id)

func validate_room_host_request(room: Room, room_id: String) -> bool:
	"""Validate that room exists and sender is host"""
	if room == null or room.host_peer_id != multiplayer.get_remote_sender_id():
		GlobalVariables.d_warning("Room not found or insufficient permissions: " + room_id, "ROOM_MANAGEMENT")
		return false
	return true

func validate_room_continue_request(room: Room, room_id: String) -> bool:
	"""Validate that room exists, its map was won (a lost one can only be retried), and sender is host"""
	if room == null or not room.is_current_map_completed or room.match_state != Room.MatchState.FINISHED or room.host_peer_id != multiplayer.get_remote_sender_id():
		GlobalVariables.d_warning("Room not found or insufficient permissions: " + room_id, "ROOM_MANAGEMENT")
		return false
	return true

#endregion

#region PLAYER SPAWNING

@rpc("any_peer", "call_local")
func notify_player_spawn(room_id: String) -> void:
	"""The client has loaded the level: place it on the map spawn tile"""
	var sender = multiplayer.get_remote_sender_id()
	if rooms.has(room_id) and rooms[room_id].rejoining_peer == sender:
		_restore_match(rooms[room_id], sender)
		return
	
	if not validate_spawn_request(sender, room_id):
		return
	
	var room = rooms[room_id]
	process_player_spawn(room, sender)

@rpc("any_peer", "call_local")
func share_player_skin(room_id: String, skin: String) -> void:
	"""Relay a player's skin to the other player of the room (cosmetic only)"""
	var sender = multiplayer.get_remote_sender_id()
	if sender not in authenticated_peers or not rooms.has(room_id) or sender not in rooms[room_id].peers_id:
		return
	if not PlayerSkins.is_valid(skin):
		return
	for peer in rooms[room_id].connected_peers():
		if peer != sender:
			ClientManager.receive_player_skin.rpc_id(peer, sender, skin)

func validate_spawn_request(sender: int, room_id: String) -> bool:
	"""Validate player spawn request"""
	if sender not in authenticated_peers:
		GlobalVariables.d_error("Unauthenticated peer: " + str(sender), "AUTHENTICATION")
		return false
		
	if not rooms.has(room_id):
		GlobalVariables.d_error("Room not found for spawn: " + room_id, "ROOM_MANAGEMENT")
		return false
		
	var room = rooms[room_id]
	if sender not in room.peers_id:
		GlobalVariables.d_error("Peer not authorized to spawn in room: " + room_id, "ROOM_MANAGEMENT")
		return false
		
	if sender in room.player_spawned:
		GlobalVariables.d_warning("Player already spawned in room: " + room_id, "ROOM_MANAGEMENT")
		return false
	
	return true

func process_player_spawn(room: Room, sender: int) -> void:
	"""Spawn the player on the 'I' tile of the room grid (never trust a client position)"""
	var spawn_position = room.get_spawn_position()
	room.player_spawned.append(sender)
	
	# Notify other player in multiplayer
	if room.peers_id.size() == 2:
		var peer_to_notify = room.peers_id[0] if room.peers_id[0] != sender else room.peers_id[1]
		if peer_to_notify != room.absent_peer:
			ClientManager.receive_player_spawn.rpc_id(peer_to_notify, sender, spawn_position)
	
	# Update player position and state
	room.players_pos[sender] = Vector2(spawn_position)
	room.players_state[sender] = room.PlayerState.IDLE

#endregion

#region PLAYER MOVEMENT

@rpc("any_peer", "call_local")
func get_client_input(room_id: String, direction: Vector2) -> void:
	var sender = multiplayer.get_remote_sender_id()
	if sender not in authenticated_peers:
		GlobalVariables.d_error("Unauthenticated peer: " + str(sender), "AUTHENTICATION")
		return
	
	if not rooms.has(room_id):
		GlobalVariables.d_error("Room not found for input: " + room_id, "ROOM_MANAGEMENT")
		return
	
	var room = rooms[room_id]
	if sender not in room.peers_id:
		GlobalVariables.d_error("Peer not allowed to send input in room: " + room_id, "ROOM_MANAGEMENT")
		return
	
	if sender not in room.player_spawned:
		GlobalVariables.d_warning("Peer " + str(sender) + " has not spawned yet, cannot move", "PLAYER_INPUT")
		return
	
	if room.match_state != Room.MatchState.ONGOING:
		return  # The match is over
	
	if direction not in VALID_DIRECTIONS:
		GlobalVariables.d_warning("Invalid direction " + str(direction) + " from peer " + str(sender), "PLAYER_INPUT")
		return
	
	if room.players_state.get(sender, room.PlayerState.IDLE) != room.PlayerState.IDLE:
		GlobalVariables.d_debug("Peer " + str(sender) + " is not idle, cannot move", "PLAYER_INPUT")
		return

	# On a conveyor that can push, the only possible move is the conveyor's one
	var conveyor_direction = get_conveyor_push(room, room.players_pos[sender])
	if conveyor_direction != Vector2.ZERO:
		direction = conveyor_direction
	handle_movement(room, sender, direction, room.players_pos[sender])

func get_conveyor_push(room: Room, pos: Vector2) -> Vector2:
	"""Direction in which the conveyor on pos moves a player, ZERO if there is none or its way is blocked"""
	var direction: Vector2 = CONVEYOR_DIRECTIONS.get(room.map_grid[pos.y][pos.x], Vector2.ZERO)
	var next_pos = pos + direction
	if next_pos.x < 0 or next_pos.y < 0 or next_pos.y >= room.map_grid.size() or next_pos.x >= room.map_grid[0].length():
		return Vector2.ZERO
	if room.map_grid[next_pos.y][next_pos.x] == "M" or is_colliding_player(room, direction, pos):
		return Vector2.ZERO
	return direction

func push_idle_player_from_conveyor(room: Room, peer_id: int, pos: Vector2, match_number: int) -> void:
	"""The client normally sends the conveyor move by itself: make it if the player is still there"""
	if rooms.get(room.room_id) != room or room.match_number != match_number or room.match_state != Room.MatchState.ONGOING:
		return
	if room.players_state.get(peer_id) != Room.PlayerState.IDLE or room.players_pos.get(peer_id) != pos:
		return
	var direction = get_conveyor_push(room, pos)
	if direction != Vector2.ZERO:
		handle_movement(room, peer_id, direction, pos)
	
func handle_movement(room: Room, sender: int, direction: Vector2, start_position: Vector2, is_first_movement: bool = true) -> void:
	var final_grid_position = move_player(room, sender, direction, start_position)
	var estimated_time = calc_estimated_time_to_pos(start_position, final_grid_position)
	if estimated_time > 0:
		if is_first_movement and room.peers_id.size() == 2:
			var peer_to_notify = room.peers_id[0] if room.peers_id[0] != sender else room.peers_id[1]
			if peer_to_notify != room.absent_peer:
				LevelManager.move_other_players.rpc_id(peer_to_notify, sender, direction)
		room.players_state[sender] = room.PlayerState.MOVING
		# Remove the player from the grid while moving
		room.players_pos[sender] = Vector2(-2, -2)
		get_tree().create_timer(estimated_time).timeout.connect(handle_player_arrive.bind(room, sender, final_grid_position, direction, room.match_number))
	else:
		send_position_fix(room, sender, final_grid_position)

func send_position_fix(room: Room, sender: int, grid_position: Vector2) -> void:
	for peer_id in room.connected_peers():
		LevelManager.fix_player_position.rpc_id(peer_id, sender, grid_position)

func is_colliding_player(room: Room, direction: Vector2, current_pos: Vector2) -> bool:
	"""Check if moving in the given direction collides with another player"""
	var next_pos = current_pos
	next_pos.x += direction.x
	next_pos.y += direction.y

	for pos in room.players_pos.values():
		if pos.x == next_pos.x and pos.y == next_pos.y:
			return true
	return false

func handle_player_arrive(room: Room, sender: int, final_grid_position: Vector2, direction: Vector2, match_number: int) -> void:
	var room_id = room.room_id
	if rooms.get(room_id) != room or sender not in room.peers_id or room.match_number != match_number:
		return  # The room was closed, the peer left or the match was restarted while this move was in flight
	room.players_state[sender] = room.PlayerState.IDLE  # Reset state after the move
	# If the final cell is now occupied, stop on the previous one
	for pos in room.players_pos.values():
		if pos.x == final_grid_position.x and pos.y == final_grid_position.y:
			final_grid_position.x += (direction.x * -1)
			final_grid_position.y += (direction.y * -1)

	room.break_ice_tiles(sender)  # Break the fragile ice crossed during the move
	if room.direction_when_colliding_player.has(sender):
		var new_direction = room.direction_when_colliding_player[sender]
		room.direction_when_colliding_player.erase(sender)  # Consume the pending move
		if not is_colliding_player(room, new_direction, final_grid_position):
			handle_movement(room, sender, new_direction, final_grid_position, false)
			return
	room.players_pos[sender] = final_grid_position
	# Notify all peers of the new position
	send_position_fix(room, sender, final_grid_position)
	if room.someone_on_exit():
		handle_end_game(room_id, true)
	if room.player_on_hole(sender):
		room.players_state[sender] = room.PlayerState.WAITING
	if room.everyone_on_hole():
		handle_end_game(room_id, false)
	if get_conveyor_push(room, final_grid_position) != Vector2.ZERO:
		get_tree().create_timer(CONVEYOR_PUSH_DELAY).timeout.connect(
			push_idle_player_from_conveyor.bind(room, sender, final_grid_position, match_number))
	GlobalVariables.d_verbose(str(multiplayer.get_unique_id()) + " Peer: " + str(sender) + " moved to " + str(final_grid_position) + " in room " + room_id, "PLAYER_INPUT")

func calc_estimated_time_to_pos(starting_pos: Vector2, final_grid_position: Vector2) -> float:
	"""Calculate movement time considering acceleration physics"""
	var distance = starting_pos.distance_to(final_grid_position) * 32  # Convert grid distance to pixels
	
	# Movement acceleration parameters (same as PlayerBase)
	var base_move_speed: float = 150.0  # Starting speed in pixels per second
	var max_move_speed: float = 400.0   # Maximum speed in pixels per second
	var acceleration_rate: float = 300.0  # Acceleration in pixels per second squared
	
	# If distance is very small, use base speed
	if distance <= 1.0:
		return distance / base_move_speed
	
	# Calculate time using kinematic equations for accelerated movement
	# For distance with acceleration: d = v0*t + 0.5*a*t^2
	# Rearranged: 0.5*a*t^2 + v0*t - d = 0
	# Using quadratic formula: t = (-v0 + sqrt(v0^2 + 2*a*d)) / a
	
	var time_to_max_speed = (max_move_speed - base_move_speed) / acceleration_rate
	var distance_to_max_speed = base_move_speed * time_to_max_speed + 0.5 * acceleration_rate * time_to_max_speed * time_to_max_speed
	
	if distance <= distance_to_max_speed:
		# Movement completes before reaching max speed - use acceleration formula
		var discriminant = base_move_speed * base_move_speed + 2 * acceleration_rate * distance
		if discriminant >= 0:
			return (-base_move_speed + sqrt(discriminant)) / acceleration_rate
		else:
			# Fallback to base speed if calculation fails
			return distance / base_move_speed
	else:
		# Movement reaches max speed - acceleration phase + constant speed phase
		var remaining_distance = distance - distance_to_max_speed
		var constant_speed_time = remaining_distance / max_move_speed
		return time_to_max_speed + constant_speed_time

func move_player(room: Room, peer_id: int, direction: Vector2, current_pos: Vector2) -> Vector2:
	"""Slide from current_pos in direction (a unit vector) until a stop condition; returns the final cell"""
	var map_width = room.map_grid[0].length()
	var map_height = room.map_grid.size()
	
	var starting_pos = current_pos
	# A unit move leaves the map after at most max(width, height) steps, so the loop is bounded
	for _step in max(map_width, map_height):
		var next_pos = Vector2.ZERO
		next_pos.y = int(current_pos.y + direction.y)
		next_pos.x = int(current_pos.x + direction.x)
		
		# Out of the map: stop on the current cell
		if next_pos.x < 0 or next_pos.x >= map_width or next_pos.y < 0 or next_pos.y >= map_height:
			break
		
		for pos in room.players_pos.values():
			if pos.x == next_pos.x and pos.y == next_pos.y:
				# Another player is on the next cell: stop and remember the move to resume it later
				room.direction_when_colliding_player[peer_id] = direction
				return current_pos

		var next_tile = room.map_grid[next_pos.y][next_pos.x]

		match next_tile:
			"M":  # Wall: stop before it
				break
			"G":  # Ice: keep sliding
				current_pos = next_pos
				continue
			"D":  # Fragile ice: keep sliding, it breaks after the move
				current_pos = next_pos
				if not room.ice_to_break.has(peer_id):
					room.ice_to_break[peer_id] = []
				room.ice_to_break[peer_id].append(next_pos)
				continue
			"T", "I", "E", "B", "1", "2", "3", "4":  # Ground, start, exit, hole, conveyors: stop on it
				current_pos = next_pos
				break
			_:  # Unknown tile: stop before it to be safe
				break
	if room.map_grid[starting_pos.y][starting_pos.x] == "D":
		if not room.ice_to_break.has(peer_id):
			room.ice_to_break[peer_id] = []
		room.ice_to_break[peer_id].append(starting_pos)
	if room.map_grid[current_pos.y][current_pos.x] == "D":
		if room.ice_to_break.has(peer_id):
			room.ice_to_break[peer_id].erase(current_pos)  # Remove damaged ice if stopping on it
	return current_pos
