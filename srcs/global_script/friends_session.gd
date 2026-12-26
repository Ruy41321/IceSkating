extends Node
# "Play with a friend": no account, no dedicated server. One player hosts the room inside their game
# (ServerManager in FRIENDS_HOST mode), the friend types the room code and joins over Epic Online
# Services: an EOS lobby carries the code, the P2P connection uses EOS NAT traversal or Epic relays.
#
# UI-agnostic API for the menus (bind to the signals, call host_room / join_room / leave):
#   state_changed(state)    State below; room_code is set while HOSTING
#   failed(message)         localized error message, the session is back to IDLE
# The host picks the difficulty (host_room(difficulty)); it travels as a lobby attribute, so the friend
# knows it (difficulty) before joining and during the match.
# If the connection drops during a match the host keeps the room and the friend tries to get back in for
# RECONNECT_SECONDS; meanwhile both see LinkPanel (link_lost). A player who leaves on purpose says goodbye first.
# The match itself then runs through ClientManager / ServerManager as in the other online modes.

signal state_changed(state: State)
signal failed(message: String)

enum State {
	IDLE,         # Nothing in progress
	STARTING,     # Initializing EOS / logging in
	CREATING,     # Host: creating the lobby
	HOSTING,      # Host: lobby ready, waiting for the friend (room_code shown)
	JOINING,      # Guest: searching and joining the lobby, connecting to the host
	PLAYING,      # Both connected: the match runs in LevelOnline
}

const CREDENTIALS_PATH = "res://eos_credentials.cfg"  # Gitignored; template: eos_credentials.cfg.example
const PROTOCOL_VERSION = "3"  # Bump when the RPC protocol or the lobby attributes change: different versions cannot play together
const ATTR_CODE = "CODE"
const ATTR_VERSION = "VERSION"
const ATTR_DIFFICULTY = "DIFFICULTY"
const DIFFICULTIES = ["", "easy", "medium", "hard"]  # "" = progressive: grows with the levels won
const MAX_MEMBERS = 2
const SEARCH_ATTEMPTS = 4
const SEARCH_RETRY_DELAY_SEC = 2.0
const RECONNECT_SECONDS = 120.0
const RECONNECT_ATTEMPT_SECONDS = 12.0  # To connect to the host, before trying again
const RECONNECT_ANSWER_SECONDS = 3.0  # For the host to answer, once EOS has connected the two devices
const RECONNECT_DELAY_SECONDS = 2.0
const GOODBYE_SECONDS = 0.5  # The connection stays open this long so that the goodbye leaves

var state: State = State.IDLE
var room_code: String = ""
var difficulty: String = ""  # Of the current room (DIFFICULTIES); the host picks it, the friend reads it from the lobby
var player_name: String = "Player"

var match_started: bool = false  # A level was started in this session: there is a match to come back to
var link_lost: bool = false  # The connection dropped during the match and may come back: the game is blocked by LinkPanel
var reconnect_seconds_left: float = 0.0  # Shown by LinkPanel; stands still while the friend is loading the level
var make_client_peer: Callable  # Guest: () -> a new MultiplayerPeer connecting to the host (null on failure)

var is_link_open: bool = false  # link_lost, but the two devices are connected again
var _attempt_failed: bool = false
var _attempt_deadline: int = 0  # Time.get_ticks_msec()
var _partner_left: bool = false  # The other player said goodbye
var _closing_peer: MultiplayerPeer = null
var _moves_before_drop: int = 0
var _link_panel: LinkPanel = null
var _eos: EosService = null
var _lobby_id: String = ""
var _is_lobby_owner: bool = false

func _ready() -> void:
	ClientManager.session_closed.connect(_on_session_closed)
	multiplayer.connected_to_server.connect(func(): if state == State.JOINING: _set_state(State.PLAYING))
	multiplayer.peer_connected.connect(func(_id): if state == State.HOSTING: _set_state(State.PLAYING))

#region PUBLIC API

func is_available() -> bool:
	"""False on Web, without the EOSG extension installed or without credentials: hide the entry then"""
	return not OS.has_feature("web") and EosService.is_supported() and not _load_credentials().is_empty()

func host_room(room_difficulty: String = "") -> void:
	"""Create a room with a difficulty (DIFFICULTIES) and wait for the friend. Ends in HOSTING (room_code set) or failed()"""
	if state != State.IDLE or not room_difficulty in DIFFICULTIES:
		return
	if not await _ensure_logged_in():
		return
	_set_state(State.CREATING)
	var code = RoomCode.generate()
	var created = await _eos.create_lobby(MAX_MEMBERS, {ATTR_CODE: code, ATTR_VERSION: PROTOCOL_VERSION, ATTR_DIFFICULTY: difficulty_name(room_difficulty)})
	if created.lobby_id != "":
		_lobby_id = created.lobby_id
		_is_lobby_owner = true
	if created.result_code != EosService.RESULT_SUCCESS:
		_fail("friends_error_create_failed")
		return

	var peer = EosService.create_peer()
	if peer.create_server(EosService.SOCKET_NAME) != OK:
		_fail("friends_error_create_failed")
		return
	room_code = code
	difficulty = room_difficulty
	ClientManager.host_friends_room(peer, code, player_name, difficulty)
	_set_state(State.HOSTING)

func join_room(code_text: String) -> void:
	"""Join the friend's room by code. Ends in PLAYING (the match starts) or failed()"""
	if state != State.IDLE:
		return
	var code = RoomCode.normalize(code_text)
	if not RoomCode.is_valid(code):
		failed.emit(LocalizationManager.get_text("friends_error_invalid_code"))
		return
	if not await _ensure_logged_in():
		return
	_set_state(State.JOINING)
	ClientManager.update_connection_status("friends_searching_room", [code])

	# A just-created lobby can take a few seconds to show up in searches: retry before giving up
	var found = {}
	for attempt in SEARCH_ATTEMPTS:
		found = await _eos.find_lobbies(ATTR_CODE, code)
		if found.result_code != EosService.RESULT_SUCCESS or not found.lobbies.is_empty():
			break
		await get_tree().create_timer(SEARCH_RETRY_DELAY_SEC).timeout
	if found.result_code != EosService.RESULT_SUCCESS:
		_fail("friends_error_no_internet")
		return
	if found.lobbies.is_empty():
		_fail("friends_error_room_not_found", [code])
		return
	var details = found.lobbies[0]
	var info = EosService.get_lobby_info(details)
	var host_version = EosService.get_lobby_attribute(details, ATTR_VERSION)
	if host_version != PROTOCOL_VERSION:
		_fail(version_error_key(host_version))
		return
	if info.get("available_slots", 0) <= 0:
		_fail("friends_error_room_full", [code])
		return

	var joined = await _eos.join_lobby(details)
	if joined == EosService.RESULT_LOBBY_TOO_MANY_PLAYERS:
		_fail("friends_error_room_full", [code])
		return
	if joined != EosService.RESULT_SUCCESS:
		_fail("friends_error_join_failed")
		return
	_lobby_id = info.lobby_id
	_is_lobby_owner = false

	make_client_peer = func() -> MultiplayerPeer:
		var client = EosService.create_peer()
		return client if client.create_client(EosService.SOCKET_NAME, info.lobby_owner_user_id) == OK else null
	var peer: MultiplayerPeer = make_client_peer.call()
	if peer == null:
		_fail("friends_error_join_failed")
		return
	room_code = code
	difficulty = difficulty_from_name(EosService.get_lobby_attribute(details, ATTR_DIFFICULTY))
	ClientManager.join_friends_room(peer, code)
	ClientManager.update_connection_status("friends_joining", [code, LocalizationManager.get_text(difficulty_label_key(difficulty))])  # Connection result: PLAYING, or ClientManager's timeout message

func leave() -> void:
	"""Stop hosting / leave the room (also when the match is over). Safe to call in any state"""
	if ClientManager.is_friends_session:
		ClientManager.quit_connection()  # Emits session_closed -> _on_session_closed
	else:
		_on_session_closed()

static func version_error_key(host_version: String) -> String:
	"""Who has to update the game, when the host's protocol version is not ours"""
	return "friends_error_version_mine" if int(host_version) > int(PROTOCOL_VERSION) else "friends_error_version_friend"

static func difficulty_name(value: String) -> String:
	"""Lobby attribute value (never empty: EOS attributes need a value)"""
	return "progressive" if value == "" else value

static func difficulty_from_name(name: String) -> String:
	return name if name in DIFFICULTIES else ""

static func difficulty_label_key(value: String) -> String:
	"""Localization key of a difficulty: difficulty_progressive / easy / medium / hard"""
	return "difficulty_" + difficulty_name(value)

#endregion

#region RECONNECTION

func _process(delta: float) -> void:
	if not link_lost or is_link_open:
		return
	reconnect_seconds_left -= delta
	if reconnect_seconds_left <= 0.0:
		if ServerManager.is_friends_host():
			ServerManager.give_up_absent_friend()  # Back to the menu, as when the friend leaves
		else:
			ClientManager.leave_to_menu("connection_lost")

func _set_link_lost(lost: bool) -> void:
	link_lost = lost
	is_link_open = false
	reconnect_seconds_left = RECONNECT_SECONDS
	if lost and _link_panel == null:
		_link_panel = LinkPanel.new()
		add_child(_link_panel)
	elif not lost and _link_panel:
		_link_panel.queue_free()
		_link_panel = null

func wait_for_friend() -> void:
	"""Host: the friend's connection dropped, ServerManager keeps their place"""
	AudioManager.play_sound("friend_left")
	_set_link_lost(true)

func friend_is_back(old_id: int, new_id: int) -> void:
	"""Host: the friend is connected again, with a new peer id, and is loading the level"""
	is_link_open = true
	if ClientManager.other_peer_id == old_id:
		ClientManager.other_peer_id = new_id
	ClientManager.peer_skins[new_id] = ClientManager.peer_skins.get(old_id, PlayerSkins.DEFAULT)
	for player in LevelManager.player_list:
		if player.my_id == old_id:
			player.my_id = new_id

func friend_is_ready() -> void:
	"""Host: the friend sees the level again, the match goes on"""
	AudioManager.play_sound("friend_joined")
	_set_link_lost(false)

func reconnect() -> bool:
	"""Guest: the connection dropped (or an attempt to restore it failed). False when there is no match to come back to"""
	if ServerManager.is_friends_host() or not match_started or _partner_left or not make_client_peer.is_valid():
		return false
	_attempt_failed = true
	is_link_open = false
	if not link_lost:
		_moves_before_drop = LevelManager.current_moves_count
		_set_link_lost(true)
		_keep_reconnecting()
	return true

func _keep_reconnecting() -> void:
	while link_lost:
		await get_tree().create_timer(RECONNECT_DELAY_SECONDS).timeout
		if not link_lost:
			return
		var peer: MultiplayerPeer = make_client_peer.call()
		if peer == null:
			continue
		ClientManager.rejoin_friends_room(peer)
		_attempt_failed = false
		# The usual handshake follows (ClientManager.connection_established ... start_game), then restore_match
		_attempt_deadline = Time.get_ticks_msec() + int(RECONNECT_ATTEMPT_SECONDS * 1000)
		if peer.has_signal("peer_connection_established"):
			# If the host has not noticed the drop yet, EOS joins the new connection to the old one without telling
			# the host's game, which then never answers. Closing it makes the host notice: the next attempt works
			Signal(peer, "peer_connection_established").connect(func(_data):
				_attempt_deadline = Time.get_ticks_msec() + int(RECONNECT_ANSWER_SECONDS * 1000))
		while link_lost and not _attempt_failed:
			is_link_open = peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
			if not is_link_open and Time.get_ticks_msec() > _attempt_deadline:
				GlobalVariables.d_warning("Reconnection attempt without an answer, trying again", "NETWORK")
				peer.close()  # Now, not at the next attempt: EOS allows one connection at a time on the socket
				break
			await get_tree().process_frame

@rpc("authority", "call_remote", "reliable")
func restore_match(positions: Dictionary, packed_original_grid: PackedByteArray, levels_completed: int, is_over: bool, has_won: bool) -> void:
	"""Guest: the level is loaded again (start_game sent the grid as it is now): put everything back as it was"""
	MapManager.map_grid_backup = Room.unpack_grid(packed_original_grid)  # What a retry starts from
	ClientManager.friends_levels_completed = levels_completed
	LevelManager.current_moves_count = _moves_before_drop
	_set_link_lost(false)
	var level = get_tree().current_scene
	if level is LevelOnline:
		level.restore_players(positions)
	if is_over:
		LevelManager.handle_end_game(has_won)

func say_goodbye_and_close() -> void:
	"""Leave on purpose: tell the other player, who would otherwise wait for us, and close the connection"""
	var peer = multiplayer.multiplayer_peer
	var tell = not _partner_left and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
		and not multiplayer.get_peers().is_empty()
	if tell:
		goodbye.rpc()
	multiplayer.multiplayer_peer = null
	if not tell:
		peer.close()
		return
	_closing_peer = peer
	var deadline := Time.get_ticks_msec() + int(GOODBYE_SECONDS * 1000)
	while Time.get_ticks_msec() < deadline:
		peer.poll()
		await get_tree().process_frame
	peer.close()
	_closing_peer = null

@rpc("any_peer", "call_remote", "reliable")
func goodbye() -> void:
	"""The other player left on purpose"""
	if not ClientManager.is_friends_session:
		return
	if ServerManager.is_friends_host() and not ServerManager.authenticated_peers.has(multiplayer.get_remote_sender_id()):
		return  # Someone who was never in the room
	_partner_left = true
	ClientManager.leave_to_menu.call_deferred("game_other_player_disconnected" if ServerManager.is_friends_host() else "friends_host_left")

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and ClientManager.is_friends_session and not multiplayer.get_peers().is_empty():
		goodbye.rpc()

#endregion

#region INTERNALS

func _ensure_logged_in() -> bool:
	"""Start EOS and log in with this device's anonymous Device ID (once per launch)"""
	if _closing_peer:
		_set_state(State.STARTING)
		while _closing_peer:  # The last session is still saying goodbye on the same socket
			await get_tree().process_frame
	if _eos and _eos.is_logged_in():
		return true
	if not is_available():
		failed.emit(LocalizationManager.get_text("friends_error_unavailable"))
		return false
	_set_state(State.STARTING)
	if _eos == null:
		_eos = EosService.new()
		add_child(_eos)
		_eos.lobby_member_status.connect(_on_lobby_member_status)
		var setup = _eos.initialize(_load_credentials(), "eos-cache" + _test_instance())
		if setup != EosService.RESULT_SUCCESS:
			GlobalVariables.d_error("EOS platform setup failed: result %d" % setup, "NETWORK")
			_eos.queue_free()
			_eos = null
			_fail("friends_error_unavailable")
			return false
	var result = await _eos.login(player_name, _test_instance() != "")
	if result != EosService.RESULT_SUCCESS:
		GlobalVariables.d_error("EOS login failed: result %d" % result, "NETWORK")
		_fail("friends_error_no_internet")
		return false
	GlobalVariables.d_info("EOS logged in, product user id " + _eos.product_user_id, "NETWORK")
	return true

func _test_instance() -> String:
	"""-- --eos-instance=N (tests): a second game instance on the same PC with its own EOS cache and a
	new Device ID, i.e. a different EOS user. Never needed on real devices"""
	return ServerManager.get_cmdline_value("eos-instance", "")

func _load_credentials() -> Dictionary:
	var config = ConfigFile.new()
	if config.load(CREDENTIALS_PATH) != OK:
		return {}
	var credentials = {}
	for key in ["product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"]:
		var value = str(config.get_value("eos", key, ""))
		if value == "":
			return {}
		credentials[key] = value
	return credentials

func _on_lobby_member_status(lobby_id: String, user_id: String, status: int) -> void:
	if lobby_id != _lobby_id or _is_lobby_owner or not (ClientManager.is_connecting or link_lost):
		return  # Once connected, a host leaving says goodbye
	if link_lost:
		if status == EosService.MEMBER_CLOSED:
			ClientManager.leave_to_menu("friends_host_left")  # The host left while we were trying to come back
	elif status == EosService.MEMBER_CLOSED or status == EosService.MEMBER_LEFT:
		_fail("friends_host_left")  # The host closed the room while we were connecting

func _on_session_closed() -> void:
	"""The friends connection is gone (left, failed, or the other player quit): leave the EOS lobby"""
	if _lobby_id != "" and _eos:
		_eos.leave_lobby(_lobby_id, _is_lobby_owner)  # Fire and forget
	_set_link_lost(false)
	match_started = false
	_partner_left = false
	make_client_peer = Callable()
	_lobby_id = ""
	_is_lobby_owner = false
	room_code = ""
	difficulty = ""
	_set_state(State.IDLE)

func _fail(message_key: String, params: Array = []) -> void:
	var message = LocalizationManager.get_text(message_key)
	if not params.is_empty():
		message = message % params
	GlobalVariables.d_warning("Friends session failed: " + message_key, "NETWORK")
	leave()
	failed.emit(message)

func _set_state(new_state: State) -> void:
	if state != new_state:
		state = new_state
		state_changed.emit(state)

#endregion
