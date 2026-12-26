extends Node
# Client side of networking: connection, RPCs received from the server, user state.
# The "server" is either the dedicated server (WebSocket) or, in friends mode, the friend hosting
# the room (EOS P2P). In friends mode the host is itself peer 1: ServerManager runs in the same
# process and the RPCs between them run locally (they are all "call_local").

signal session_closed  # quit_connection() closed the connection: friends mode leaves its EOS lobby here

#region CONSTANTS

const ANSWER_TIMEOUT = 20.0  # Seconds to wait for the answer to our authentication (the server may wait 15 s for the API)

#endregion

#region CONNECTION VARIABLES

var current_room_id: String = ""
var peer_skins: Dictionary = {}  # Peer id -> skin (PlayerSkins) of the other players, sent by the server
var connection_status_label: Label
var start_menu_instance = null
var current_status_key: String = ""  # Localization key of the current status message
var current_status_params: Array = []  # Parameters of the current status message

#endregion

#region MULTIPLAYER STATE

var is_host: bool = false
var is_friends_session: bool = false  # Playing with a friend over EOS P2P: no account, nothing saved
var friends_levels_completed: int = 0  # Friends mode: levels won in this session (not saved anywhere)
var my_peer_id: int = 0
var other_peer_id: int = 0

#endregion

#region SCENE PATHS

var level_online_path: String = GlobalVariables.level_online_path
var start_menu_path: String = GlobalVariables.start_menu_path

#endregion

#region AUTHENTICATION DATA

var is_logged_in: bool = false
var user_data: Dictionary = {}

#endregion

#region CONNECTION MANAGEMENT

var connection_timeout_timer: Timer
var is_connecting: bool = false
var connection_success: bool = false

#endregion

#region CLIENT CONNECTION

func _ready() -> void:
	"""Initialize client manager and setup localization"""
	# Refresh the status message when the language changes
	LocalizationManager.language_changed.connect(_on_language_changed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.peer_packet.connect(_on_peer_packet)

func _on_language_changed(_new_language: String) -> void:
	"""Update current status message when language changes"""
	if not current_status_key.is_empty() and connection_status_label and connection_status_label.visible:
		update_connection_status(current_status_key, current_status_params)

func become_client(room_id: String) -> void:
	"""Establish connection to server and join specified room"""
	if is_connecting:
		GlobalVariables.d_warning("Connection already in progress...", "NETWORK")
		return
	
	# Production: the game server lives at /ws on the API host resolved through the service registry
	var websocket_url = ServiceRegistry.websocket_url_for(GameAPI.effective_api_base_url)
	if LevelManager.use_local_server:
		websocket_url = GlobalVariables.LOCAL_WEBSOCKET_URL
	var client_peer = WebSocketMultiplayerPeer.new()
	if client_peer.create_client(websocket_url) != OK:
		push_error("Failed to create WebSocket client connection")
		GlobalVariables.d_error("WebSocket connection failed to: " + websocket_url, "NETWORK")
		return
		
	multiplayer.multiplayer_peer = client_peer
	is_connecting = true
	connection_success = false
	current_room_id = room_id
	GlobalVariables.d_info("Attempting connection to server: " + websocket_url, "NETWORK")
		
	setup_connection_timeout()

func host_friends_room(peer: MultiplayerPeer, room_id: String, player_name: String, difficulty: String = "") -> void:
	"""Friends mode, host: run the room logic in this client on peer (already listening) and wait for the friend"""
	reset_variables()
	is_friends_session = true
	friends_levels_completed = 0
	current_room_id = room_id
	my_peer_id = 1
	ServerManager.start_friends_host(peer, room_id, player_name, difficulty)
	update_connection_status("friends_waiting_for_friend", [room_id])

func join_friends_room(peer: MultiplayerPeer, room_id: String) -> void:
	"""Friends mode, guest: peer is connecting to the host; the usual handshake then joins room_id"""
	reset_variables()
	is_friends_session = true
	friends_levels_completed = 0
	multiplayer.multiplayer_peer = peer
	is_connecting = true
	current_room_id = room_id
	update_connection_status("game_connecting")
	setup_connection_timeout()

func rejoin_friends_room(peer: MultiplayerPeer) -> void:
	"""Friends mode, guest: try to go back to the current room on a new connection (see FriendsSession)"""
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = peer
	is_connecting = true

func setup_connection_timeout() -> void:
	"""Setup connection timeout timer to handle failed connections"""
	# WebSocket connections might need more time, especially in browsers; P2P may need NAT traversal or a relay
	var timeout_duration = 20.0 if is_friends_session else (10.0 if OS.has_feature("web") else 5.0)
	start_timeout(timeout_duration, _on_connection_timeout)
	GlobalVariables.d_debug("Connection timeout set to " + str(timeout_duration) + " seconds", "NETWORK")

func start_timeout(seconds: float, on_timeout: Callable) -> void:
	cleanup_timeout_timer()
	connection_timeout_timer = Timer.new()
	connection_timeout_timer.one_shot = true
	connection_timeout_timer.timeout.connect(on_timeout)
	add_child(connection_timeout_timer)
	connection_timeout_timer.start(seconds)

func _on_answer_timeout() -> void:
	"""Connected, but our authentication got no answer: usually the server has other RPCs (another version)"""
	GlobalVariables.d_error("The server does not answer: different version?", "NETWORK")
	leave_to_menu("connection_no_answer")

func _on_peer_packet(sender_id: int, packet: PackedByteArray) -> void:
	"""First message of the dedicated server: its protocol version (older servers send none)"""
	var text = packet.get_string_from_utf8()
	if sender_id != 1 or is_friends_session or not text.begins_with(ServerManager.VERSION_PACKET_PREFIX):
		return
	var server_version = int(text.trim_prefix(ServerManager.VERSION_PACKET_PREFIX))
	if server_version == ServerManager.PROTOCOL_VERSION:
		return
	GlobalVariables.d_error("Protocol version %d, server %d" % [ServerManager.PROTOCOL_VERSION, server_version], "NETWORK")
	leave_to_menu.call_deferred("connection_game_outdated" if server_version > ServerManager.PROTOCOL_VERSION else "connection_server_outdated")

func _on_connection_timeout() -> void:
	"""Handle connection timeout"""
	if is_connecting and not connection_success:
		GlobalVariables.d_error("Connection timeout: Failed to connect to server", "NETWORK")
		is_connecting = false
		
		quit_connection()
		show_connection_error(LocalizationManager.get_text("connection_timeout"))

	cleanup_timeout_timer()

func cleanup_timeout_timer() -> void:
	"""Clean up the connection timeout timer"""
	if connection_timeout_timer:
		connection_timeout_timer.queue_free()
		connection_timeout_timer = null

func show_connection_error(error_message: String) -> void:
	"""Display connection error to user"""
	AudioManager.play_ui_sound("error")
	if connection_status_label:
		update_connection_status("connection_error", [error_message])

#endregion

#region CONNECTION CALLBACKS

@rpc("authority", "call_local")
func connection_established() -> void:
	"""Called when connection to server is successfully established"""
	# Now we can get our unique ID from the server
	my_peer_id = multiplayer.get_unique_id()
	GlobalVariables.d_info("Connection established with server. Peer ID: " + str(my_peer_id), "NETWORK")
	is_connecting = false
	connection_success = true

	cleanup_timeout_timer()
	if is_friends_session:
		ServerManager.authenticate_peer.rpc_id(1, "", FriendsSession.player_name)  # Never send our token to a friend's device
	else:
		start_timeout(ANSWER_TIMEOUT, _on_answer_timeout)
		ServerManager.authenticate_peer.rpc_id(1, GameAPI.auth_token, user_data.get("username", ""))

#endregion

#region CONNECTION UTILITIES

func is_connection_open() -> bool:
	"""Check if connection to server is active"""
	return multiplayer.multiplayer_peer != null

func reset_variables() -> void:
	"""Reset all connection-related variables to default state"""
	current_room_id = ""
	is_host = false
	is_friends_session = false
	my_peer_id = 0
	other_peer_id = 0
	is_connecting = false
	connection_success = false
	current_status_key = ""
	current_status_params = []
	cleanup_timeout_timer()

func quit_connection() -> void:
	"""Close connection to server (or stop hosting the friends room) and reset state"""
	if multiplayer.multiplayer_peer:
		if is_friends_session:
			FriendsSession.say_goodbye_and_close()
		else:
			multiplayer.multiplayer_peer.close()
			multiplayer.multiplayer_peer = null
		ServerManager.stop_friends_host()
		reset_variables()
		GlobalVariables.d_info("Disconnected from server.", "NETWORK")
		session_closed.emit()

func leave_to_menu(message_key: String) -> void:
	"""Close the connection and go back to the start menu (or stay there) showing message_key"""
	AudioManager.play_sound("friend_left")
	quit_connection()
	if get_tree().current_scene and get_tree().current_scene.name == "LevelOnline":
		GlobalVariables.exit_message_key = message_key
		LevelManager.wipe_player_list()
		get_tree().change_scene_to_file(start_menu_path)
	else:
		update_connection_status(message_key)

func _on_server_disconnected() -> void:
	"""The dedicated server or the friend hosting the room went away"""
	GlobalVariables.d_warning("Connection to the server lost", "NETWORK")
	if is_friends_session and FriendsSession.reconnect():
		return
	leave_to_menu.call_deferred("friends_host_left" if is_friends_session else "connection_lost")

func _on_connection_failed() -> void:
	"""The transport gave up connecting (before the timeout timer)"""
	if is_friends_session and FriendsSession.reconnect():
		return
	if is_connecting:
		_on_connection_timeout()

#endregion

#region PEER DISCONNECTION HANDLING

@rpc("authority", "call_local")
func peer_disconnected(peer_id: int) -> void:
	"""Handle peer disconnection event"""
	GlobalVariables.d_info("Peer disconnected - ID: " + str(peer_id), "NETWORK")
	# Deferred: on the friends host this runs inside ServerManager's peer_disconnected handler
	leave_to_menu.call_deferred("game_other_player_disconnected")

#endregion

#region ROOM STATUS MESSAGES

@rpc("authority", "call_local")
func room_created(room_id: String) -> void:
	"""Display room creation confirmation"""
	update_connection_status("connection_room_created", [room_id])

@rpc("authority", "call_local")
func waiting_for_opponent() -> void:
	"""Display waiting for opponent message"""
	update_connection_status("connection_waiting_opponent")

@rpc("authority", "call_local")
func room_full(room_id: String) -> void:
	"""Display room full error"""
	AudioManager.play_ui_sound("error")
	update_connection_status("connection_room_full", [room_id])

@rpc("authority", "call_local")
func already_in_room(room_id: String) -> void:
	"""Display already in room error"""
	AudioManager.play_ui_sound("error")
	update_connection_status("connection_already_in_room", [room_id])

@rpc("authority", "call_local")
func room_not_found(room_id: String) -> void:
	"""Display room not found error"""
	if is_friends_session and FriendsSession.link_lost:
		leave_to_menu("friends_host_left")  # Reconnecting: the friend is hosting another room now
		return
	AudioManager.play_ui_sound("error")
	update_connection_status("connection_room_not_found", [room_id])

@rpc("authority", "call_local")
func server_full() -> void:
	"""The server refused the connection: too many players"""
	AudioManager.play_ui_sound("error")
	update_connection_status("connection_server_full")

func update_connection_status(localization_key: String, params: Array = []) -> void:
	"""Update connection status label with localized message"""
	if connection_status_label:
		current_status_key = localization_key
		current_status_params = params
		var message = LocalizationManager.get_text(localization_key)
		
		# Apply parameters if provided
		if params.size() > 0:
			message = message % params
		
		connection_status_label.visible = true
		connection_status_label.text = message

#endregion

#region GAME SESSION MANAGEMENT

@rpc("authority", "call_local")
func start_game(room_id: String, peers_id: Array, host_peer_id: int, map_grid) -> void:
	"""Initialize game session with provided data. map_grid: Array of rows, or Room.pack_grid() bytes (friends mode)"""
	if map_grid is PackedByteArray:
		map_grid = Room.unpack_grid(map_grid)
	FriendsSession.match_started = is_friends_session
	current_room_id = room_id
	determine_other_peer_id(peers_id)
	determine_host_status(host_peer_id)
	if other_peer_id != my_peer_id and not get_tree().current_scene is LevelOnline:  # Not again at every level
		AudioManager.play_sound("friend_joined")
	setup_game_environment(map_grid)

func determine_other_peer_id(peers_id: Array) -> void:
	"""Determine the other player's peer ID"""
	other_peer_id = peers_id[1] if peers_id[0] == my_peer_id and peers_id.size() >= 2 else peers_id[0]

func determine_host_status(host_peer_id: int) -> void:
	"""Determine if this client is the host"""
	is_host = (my_peer_id == host_peer_id)

func setup_game_environment(map_grid: Array) -> void:
	"""Setup game environment and transition to level"""
	MapManager.set_map_grid(map_grid)
	LevelManager.wipe_player_list()
	LevelManager.reset_bonus_life_for_new_level()
	get_tree().change_scene_to_file(level_online_path)

#endregion

#region AUTHENTICATION HANDLING

@rpc("authority", "call_local")
func authentication_successfull(player_data: Dictionary) -> void:
	"""Handle successful authentication"""
	cleanup_timeout_timer()
	if start_menu_instance and not is_friends_session:
		start_menu_instance.authentication_successfull(player_data)
	ServerManager.join_room.rpc_id(1, current_room_id)

@rpc("authority", "call_local")
func authentication_failed(status: String) -> void:
	"""Handle failed authentication"""
	cleanup_timeout_timer()
	if start_menu_instance and not is_friends_session:
		start_menu_instance.authentication_failed(status)
	quit_connection()

@rpc("authority", "call_local")
func account_already_in_use() -> void:
	"""Handle account already in use error"""
	cleanup_timeout_timer()
	AudioManager.play_ui_sound("error")
	update_connection_status("connection_account_in_use")

#endregion

#region ERROR HANDLING

@rpc("authority", "call_local")
func map_loading_failed() -> void:
	"""Handle map loading failure"""
	AudioManager.play_ui_sound("error")
	update_connection_status("connection_map_loading_failed")

@rpc("authority", "call_local")
func handle_end_game(has_win: bool, win_strike: int = -1) -> void:
	"""Handle end game event"""
	if has_win:
		LevelManager.on_map_completed()
	if has_win and is_friends_session:
		friends_levels_completed += 1
	elif has_win and not LevelManager.is_ranked_mode:
		user_data.set("mapsCompleted", user_data.get("mapsCompleted", 0) + 1)
	LevelManager.handle_end_game(has_win, win_strike)

func get_levels_completed() -> int:
	"""Levels completed shown at the end of a match: the account total, or this session's in friends mode"""
	return friends_levels_completed if is_friends_session else user_data.get("mapsCompleted", 0)

#endregion

#region LEVEL MANAGEMENT

func notify_retry() -> void:
	"""Request level retry (host only)"""
	if not is_host:
		GlobalVariables.d_warning("Only the host can manage the level.", "ROOM_MANAGEMENT")
		return
	ServerManager.retry_level.rpc_id(1, current_room_id)

@rpc("authority", "call_local")
func restart_match() -> void:
	"""Restart current match"""
	LevelManager.on_match_restarted()
	LevelManager.wipe_player_list()
	MapManager.reset_map_grid()
	get_tree().reload_current_scene()

func notify_continue() -> void:
	"""Request continue to next level (host only)"""
	if not is_host:
		GlobalVariables.d_warning("Only the host can manage the level.", "ROOM_MANAGEMENT")
		return
	LevelManager.wipe_player_list()
	ServerManager.continue_next_level.rpc_id(1, current_room_id)

func handle_exit() -> void:
	"""Handle game exit and cleanup"""
	if is_connection_open():
		quit_connection()
		
	if get_tree().current_scene.name == "LevelOnline":
		get_tree().change_scene_to_file(start_menu_path)
		LevelManager.wipe_player_list()
	else:
		GlobalVariables.d_debug("Current scene: " + get_tree().current_scene.name, "GAME_STATE")

#endregion

#region PLAYER SPAWNING

func notify_player_spawn() -> void:
	"""Tell the server the level is loaded: it places the player on the map spawn and notifies the partner.
	Also shares the skin picked in the lobby, so the partner sees it."""
	ServerManager.notify_player_spawn.rpc_id(1, current_room_id)
	ServerManager.share_player_skin.rpc_id(1, current_room_id, PlayerSkins.selected())

@rpc("authority", "call_local")
func receive_player_skin(sender_id: int, skin: String) -> void:
	"""The partner's skin (relayed by the server); the online level decides the colour styles"""
	peer_skins[sender_id] = PlayerSkins.known(skin)  # Before the styles are decided: two kids must not look the same
	if get_tree().current_scene and get_tree().current_scene.has_method("apply_skins"):
		get_tree().current_scene.apply_skins()

@rpc("authority", "call_local")
func receive_player_spawn(sender_id: int, spawn_position: Vector2i) -> void:
	"""Handle received player spawn notification"""
	if sender_id == my_peer_id:
		return  # Don't handle own spawn
		
	if not get_tree().current_scene.has_method("spawn_player"):
		GlobalVariables.d_error("Current scene doesn't have 'spawn_player' method", "GAME_STATE")
		return
		
	get_tree().current_scene.spawn_player(spawn_position, sender_id)
	GlobalVariables.d_debug("Player spawn received from ID: " + str(sender_id) + " at position: " + str(spawn_position), "NETWORK")

#endregion

#region PLAYER_MANAGEMENT

func update_user_data() -> void:
	"""Update user_data dictionary with values from server"""
	if not GameAPI.is_authenticated():
		GlobalVariables.d_warning("Cannot update user data: user not authenticated", "PLAYER_MANAGEMENT")
		user_data.clear()
		is_logged_in = false
		return
	
	GlobalVariables.d_debug("Updating user data from server...", "PLAYER_MANAGEMENT")
	
	# Verify token and get updated user information
	var verification_result = await GameAPI.verify_token(GameAPI.auth_token)
	
	if verification_result.success and verification_result.data.has("valid") and verification_result.data.valid:
		# Extract user data from verification response
		var server_user_data = verification_result.data.get("user", {})

		var processed_user_data = GameAPI.convert_user_data_to_integers(server_user_data)
		# Update local user_data with server values
		user_data.clear()
		user_data = processed_user_data
		
		# Ensure is_logged_in reflects authentication status
		is_logged_in = true
		
		GlobalVariables.d_info("User data updated successfully", "PLAYER_MANAGEMENT")
	elif verification_result.code == 401:
		# The session was revoked (logout elsewhere, password reset, account deleted): log out
		GlobalVariables.d_error("Failed to update user data: token rejected", "PLAYER_MANAGEMENT")
		GameAPI.handle_token_expiration()
	else:
		# Network or server trouble: keep the session and the last known data
		GlobalVariables.d_warning("Could not update user data: " + str(verification_result.error), "PLAYER_MANAGEMENT")

#endregion
