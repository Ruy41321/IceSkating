class_name OnlineMenu
extends VBoxContainer
# Lobby sheet "Online" (dedicated server): Career solo or duo (quick join, private room, room code) and
# Ranked (the leaderboards have their own button in the lobby's top bar). Playing needs an account; when the backend is down the sheet says so
# and points to Play with a friend / Quick play instead.

var lobby: Node  # The lobby (start_menu.gd): opens sheets, knows the server status

var _texts: Array = []  # [node, localization key]
var _offline_box := PanelContainer.new()
var _login_box := VBoxContainer.new()
var _play_buttons: Array[Button] = []  # Disabled while a match is being prepared
var _duo_box := VBoxContainer.new()
var _code_edit := LineEdit.new()
var _server_online := true

func _ready() -> void:
	# Backend down
	_offline_box.theme_type_variation = "BannerPanel"
	add_child(_offline_box)
	var offline_column := VBoxContainer.new()
	_offline_box.add_child(offline_column)
	offline_column.add_child(_label("lobby_online_offline", "Label"))
	var fallback_row := VBoxContainer.new()  # Stacked: three buttons do not fit side by side on a phone
	offline_column.add_child(fallback_row)
	if lobby.show_friends:
		fallback_row.add_child(_button("game_play_with_friend", "PrimaryButton", func(): lobby.open_sheet("friends")))
	fallback_row.add_child(_button("lobby_quick_play", "PrimaryButton" if not lobby.show_friends else "Button", func(): lobby.open_sheet("quick")))
	fallback_row.add_child(_button("menu_retry", "Button", func(): lobby.refresh_server_status(true)))

	# Not logged in
	add_child(_login_box)
	_login_box.add_child(_label("lobby_login_hint", "MutedLabel"))
	_login_box.add_child(_button("lobby_login_register", "PrimaryButton", func(): lobby.open_sheet("account")))

	# Career
	add_child(_label("game_career", "HeadingLabel"))
	add_child(_label("lobby_career_desc", "MutedLabel"))
	var career_row := _row()
	career_row.add_child(_play_button("lobby_solo", "PrimaryButton", _on_single_player_pressed))
	career_row.add_child(_play_button("lobby_duo", "Button", _on_duo_pressed))
	add_child(_duo_box)
	_duo_box.add_child(_label("lobby_duo_desc", "MutedLabel"))
	var duo_row := HBoxContainer.new()
	_duo_box.add_child(duo_row)
	duo_row.add_child(_play_button("game_quick_join", "Button", _on_quick_join_pressed))
	duo_row.add_child(_play_button("game_create_room", "Button", _on_new_room_pressed))
	for button in duo_row.get_children():
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var code_row := HBoxContainer.new()
	_duo_box.add_child(code_row)
	_code_edit.max_length = 6
	_code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.text_submitted.connect(func(_text): _on_join_code_pressed())
	_texts.append([_code_edit, "game_room_placeholder"])
	code_row.add_child(_code_edit)
	code_row.add_child(_play_button("friends_join_room", "Button", _on_join_code_pressed))

	# Ranked
	add_child(_label("game_ranked", "HeadingLabel"))
	add_child(_label("lobby_ranked_desc", "MutedLabel"))
	_row().add_child(_play_button("lobby_play_ranked", "PrimaryButton", _on_ranked_pressed))

	LocalizationManager.language_changed.connect(func(_language): update_texts())
	update_texts()
	refresh()

func update_texts() -> void:
	for entry in _texts:
		var property = "placeholder_text" if entry[0] is LineEdit else "text"
		entry[0].set(property, LocalizationManager.get_text(entry[1]))

func open() -> void:
	_duo_box.hide()
	_code_edit.text = ""
	if is_node_ready():
		refresh()

func close() -> void:
	"""The sheet was closed: drop a connection that is still being set up (old Back behaviour)"""
	if not ClientManager.current_room_id.is_empty() and not ClientManager.is_friends_session:
		ClientManager.quit_connection()

func refresh() -> void:
	if not is_node_ready():
		return
	_offline_box.visible = not _server_online
	_login_box.visible = not ClientManager.is_logged_in and not LevelManager.use_local_server

func set_server_online(online: bool) -> void:
	_server_online = online
	refresh()

func set_busy(busy: bool) -> void:
	for button in _play_buttons:
		button.disabled = busy

#region ACTIONS

func _connect_to(room: String) -> void:
	if not lobby.require_login():
		return
	ClientManager.update_connection_status("game_connecting")
	# The access token may have expired while the app was in the background: renew it before sending it
	if not LevelManager.use_local_server and not await GameAPI.ensure_fresh_token():
		ClientManager.update_connection_status("error_network_error" if GameAPI.has_saved_session() else "account_session_expired")
		if not GameAPI.has_saved_session():
			lobby.require_login()
		return
	ClientManager.become_client(room)

func _on_single_player_pressed() -> void:
	LevelManager.is_ranked_mode = false
	_connect_to("single_player")

func _on_duo_pressed() -> void:
	if lobby.require_login():
		LevelManager.is_ranked_mode = false
		_duo_box.visible = not _duo_box.visible

func _on_quick_join_pressed() -> void:
	LevelManager.is_ranked_mode = false
	_connect_to("quick_join")

func _on_new_room_pressed() -> void:
	LevelManager.is_ranked_mode = false
	_connect_to("new_private")

func _on_join_code_pressed() -> void:
	var code = _code_edit.text.strip_edges()
	if code.is_empty():
		_on_quick_join_pressed()
		return
	LevelManager.is_ranked_mode = false
	_connect_to(code)

func _on_ranked_pressed() -> void:
	LevelManager.is_ranked_mode = true
	_connect_to("ranked")

#endregion

#region HELPERS

func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	add_child(row)
	return row

func _label(key: String, variation: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_texts.append([label, key])
	return label

func _button(key: String, variation: String, on_pressed: Callable, sound := "click") -> Button:
	var button := Button.new()
	button.theme_type_variation = variation
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(func():
		AudioManager.play_ui_sound(sound)
		on_pressed.call())
	_texts.append([button, key])
	return button

func _play_button(key: String, variation: String, on_pressed: Callable) -> Button:
	var button := _button(key, variation, on_pressed, "start")
	_play_buttons.append(button)
	return button

#endregion
