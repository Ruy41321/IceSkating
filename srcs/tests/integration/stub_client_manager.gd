extends "res://global_script/client_manager.gd"
# ClientManager replacement for the integration test: same RPCs (inherited), but the handlers only
# record what the server sent instead of driving menus and scenes.

var events: Array = []  # [event_name, args...]

func authentication_successfull(player_data: Dictionary) -> void:
	cleanup_timeout_timer()
	events.append(["auth_ok", player_data])
	if is_friends_session:
		super(player_data)  # Friends mode: the real handler joins the room typed by the player

func authentication_failed(status: String) -> void:
	events.append(["auth_failed", status])

func waiting_for_opponent() -> void:
	events.append(["waiting"])

func map_loading_failed() -> void:
	events.append(["map_loading_failed"])

func start_game(room_id: String, peers_id: Array, host_peer_id: int, map_grid) -> void:
	if map_grid is PackedByteArray:  # Friends mode sends the grid compressed
		map_grid = Room.unpack_grid(map_grid)
	FriendsSession.match_started = is_friends_session
	current_room_id = room_id
	events.append(["start_game", map_grid, peers_id, host_peer_id])

func receive_player_spawn(sender_id: int, spawn_position: Vector2i) -> void:
	events.append(["spawn", sender_id, spawn_position])

func handle_end_game(has_win: bool, win_strike: int = -1) -> void:
	events.append(["end_game", has_win, win_strike])

func peer_disconnected(peer_id: int) -> void:
	events.append(["peer_disconnected", peer_id])

func server_full() -> void:
	events.append(["server_full"])

func leave_to_menu(message_key: String) -> void:
	events.append(["left", message_key])
	quit_connection()

func find_event(event_name: String):
	for event in events:
		if event[0] == event_name:
			return event
	return null
