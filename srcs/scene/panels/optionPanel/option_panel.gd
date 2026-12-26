class_name OptionPanel
extends Control
## In-game HUD and menu, built in code in the lobby's frosted-glass style (LobbyStyle colours of the
## current day/night theme). Lives in PlayerCam/CanvasLayer, one per player camera.
## - HUD (top bar, finger-sized): moves counter, ranked bonus lives, camera button (see PlayerCam) and pause button
##   (can be hidden in the settings).
## - Menu card (pause button, Esc, Start or a double tap): pause, retry/exit confirmation, volume, end of match
##   (LevelManager.handle_end_game() calls display_end_game()). The end of match shows the player's character on the ice
##   next to the result: happy when they won, in the water when they lost.
## Online, only the panel of the local player's camera reacts to input and shows the HUD.

enum View { PAUSE, CONFIRM, VOLUME, END }

const CARD_WIDTH := 560.0
const END_CARD_WIDTH := 840.0  # With the character next to the result
const STAGE_WIDTH := 320.0
const MARGIN := 20.0
const BUTTON_HEIGHT := 60.0
const DOUBLE_TAP_SECONDS := 0.3
const DOUBLE_TAP_DISTANCE := 100.0

var has_win: bool = false
var is_match_over: bool = false
var current_scene: Node
var player_id: int = -1:  # Online: id of the player owning this camera (set by PlayerCam)
	set(value):
		player_id = value
		_update_hud()

var fetch_ranked: Callable = GameAPI.get_leaderboard.bind(LeaderboardPanel.ROWS)  # Tests and screenshots replace it
var colors: Dictionary
var pending_action: String = ""  # "retry" or "back" while the confirmation is shown
var _view := View.PAUSE
var _win_strike := -1
var _ranked_board := {}  # The leaderboard's answer, {} until it arrives: for the next goal
var _shown_moves := -1

# Double tap (touch) to open/close the menu
var last_tap_time: float = 0.0
var last_tap_position: Vector2 = Vector2.ZERO
var tap_count: int = 0

var _hud := HBoxContainer.new()
var _moves_label := Label.new()
var _difficulty_label := Label.new()  # Play with a friend: the difficulty the host picked
var _lives_box := HBoxContainer.new()
var _corner := HBoxContainer.new()  # Camera and pause buttons
var _camera_button := Button.new()  # Toggle: the input moves the camera instead of the player
var _pause_button := Button.new()
var _menu := Control.new()  # Dim + card, shown while the menu is open
var _card_box := Control.new()  # Frosted backdrop + card
var _card := PanelContainer.new()
var _title := Label.new()
var _stage := IceStage.new(STAGE_WIDTH, 190)  # End of match: the player's character
var _tiles := HBoxContainer.new()  # End of match: moves, streak, levels completed
var _hearts := HBoxContainer.new()  # Ranked: bonus lives
var _goal := Label.new()  # Ranked, end of match: whom to pass next
var _info := Label.new()
var _buttons := VBoxContainer.new()
var _confirm_row := HBoxContainer.new()
var _volume_box := VBoxContainer.new()
var _volume_sliders := VBoxContainer.new()
var continue_button: Button
var next_level_button: Button
var retry_button: Button
var volume_button: Button
var back_button: Button
var yes_button: Button
var no_button: Button
var close_volume_button: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	colors = LobbyStyle.colors(ArtPalette.current_theme())
	theme = LobbyStyle.make_theme(colors)
	current_scene = get_tree().current_scene
	_build_hud()
	_build_menu()
	LocalizationManager.language_changed.connect(func(_language): update_all_texts())
	get_viewport().size_changed.connect(_layout)
	hide_panel(false)
	update_all_texts()


func _exit_tree() -> void:
	# Leaving the level with the menu open (Back to menu, end of match): the flag would block the lobby's skater
	if is_open() or is_match_over:
		GlobalVariables.is_option_panel_open = false


func _process(_delta: float) -> void:
	if _hud.visible and LevelManager.current_moves_count != _shown_moves:
		_shown_moves = LevelManager.current_moves_count
		_moves_label.text = LocalizationManager.get_text("hud_moves", [_shown_moves])


func _input(event: InputEvent) -> void:
	if not _is_local() or FriendsSession.link_lost or not visible:  # Hidden by PlayerCam during the level intro
		return
	if _is_menu_event(event) and not is_match_over:
		toggle_menu()
		get_viewport().set_input_as_handled()
	elif is_open() and KeyNavigation.start_focus(event, _card):
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch and (event.index > 0 or is_camera_locked()):
		tap_count = 0  # The fingers move the camera: not a double tap
	elif event is InputEventScreenTouch and event.pressed and not is_match_over:
		if handle_double_tap(event.position):
			get_viewport().set_input_as_handled()


#region BUILD

func _build_hud() -> void:
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", LobbyStyle.box(colors.glass, 40, 18, 8, colors.border, 1))
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(chip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	chip.add_child(row)
	_moves_label.add_theme_font_size_override("font_size", Settings.font_size(22))
	row.add_child(_moves_label)
	_difficulty_label.theme_type_variation = "AccentLabel"
	row.add_child(_difficulty_label)
	_lives_box.add_theme_constant_override("separation", 4)
	row.add_child(_lives_box)

	_corner.add_theme_constant_override("separation", 12)
	_corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_corner)
	for button in [_camera_button, _pause_button]:
		button.theme_type_variation = "ChipButton"
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER  # Icon only: centred in the round chip, not on its left padding
		button.custom_minimum_size = Vector2(64, 64)
		button.focus_mode = Control.FOCUS_NONE
		_corner.add_child(button)
	_pause_button.icon = _pause_icon()
	_pause_button.pressed.connect(toggle_menu)
	_camera_button.icon = _camera_icon()
	_camera_button.toggle_mode = true
	_camera_button.toggled.connect(func(_is_on): AudioManager.play_ui_sound("select"))
	for state in ["pressed", "hover_pressed"]:  # On: filled with the accent colour
		_camera_button.add_theme_stylebox_override(state, LobbyStyle.box(colors.accent, 40, 16, 8))
		_camera_button.add_theme_color_override("icon_%s_color" % state, colors.background)


func _build_menu() -> void:
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu)
	var dim := ColorRect.new()
	dim.color = Color(colors.background, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(dim)
	_menu.add_child(_card_box)
	var frost := ColorRect.new()
	frost.material = ShaderMaterial.new()
	frost.material.shader = preload("res://art/shader/frost.gdshader")
	frost.set_anchors_preset(Control.PRESET_FULL_RECT)
	frost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_box.add_child(frost)
	_card_box.resized.connect(func(): frost.material.set_shader_parameter("rect_size", _card_box.size))
	_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_box.add_child(_card)

	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", 26)
	_card.add_child(halves)
	_stage.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	halves.add_child(_stage)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 14)
	halves.add_child(column)
	_title.theme_type_variation = "HeadingLabel"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_title)
	var line := ColorRect.new()
	line.color = Color(colors.accent, 0.6)
	line.custom_minimum_size.y = 2
	column.add_child(line)
	column.add_child(_tiles)
	_hearts.alignment = BoxContainer.ALIGNMENT_CENTER
	_hearts.add_theme_constant_override("separation", 6)
	column.add_child(_hearts)
	_goal.theme_type_variation = "AccentLabel"
	_goal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_goal)
	LobbyStyle.fit(_goal, 20, 14)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_theme_font_size_override("font_size", Settings.font_size(22))
	column.add_child(_info)

	column.add_child(_buttons)
	continue_button = _button(_buttons, "PrimaryButton", func(): hide_panel())
	next_level_button = _button(_buttons, "PrimaryButton", _on_next_level_button_pressed)
	retry_button = _button(_buttons, "", _on_retry_button_pressed)
	volume_button = _button(_buttons, "", _on_volume_button_pressed)
	back_button = _button(_buttons, "", _on_back_button_pressed)

	column.add_child(_confirm_row)
	no_button = _button(_confirm_row, "", _on_no_button_pressed)
	yes_button = _button(_confirm_row, "PrimaryButton", _on_yes_button_pressed)
	for button in [no_button, yes_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	column.add_child(_volume_box)
	_volume_box.add_child(_volume_sliders)
	close_volume_button = _button(_volume_box, "", hide_volume_options)


func _button(parent: Container, variation: String, action: Callable) -> Button:
	var button := Button.new()
	button.theme_type_variation = variation
	button.custom_minimum_size.y = BUTTON_HEIGHT
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _pause_icon() -> Texture2D:
	return LobbyStyle.icon('<path d="M5 3h5v18h-5zM14 3h5v18h-5z"/>', 24, colors.text)


func _camera_icon() -> Texture2D:
	"""Four arrows from the centre: move the view. White, tinted by the button"""
	var arrow := '<path d="M12 0l5 5h-4v7h-2v-7h-4z" transform="rotate(%d 12 12)"/>'
	return LobbyStyle.icon("".join([0, 90, 180, 270].map(func(angle): return arrow % angle)), 24, Color.WHITE)


func _relayout() -> void:
	"""Lay out now and again next frame, once wrapped labels know their width (containers never shrink by themselves)"""
	_layout()
	await get_tree().process_frame
	_layout()


func _layout() -> void:
	var area := get_viewport_rect().size
	_hud.position = Vector2(MARGIN, MARGIN)
	_hud.size = _hud.get_combined_minimum_size()
	_corner.size = _corner.get_combined_minimum_size()
	_corner.position = Vector2(area.x - MARGIN - _corner.size.x, MARGIN)
	var width := minf(END_CARD_WIDTH if _view == View.END else CARD_WIDTH, area.x - 2 * MARGIN)
	_card.size = Vector2(width, 0)
	var height := minf(_card.get_combined_minimum_size().y, area.y - 2 * MARGIN)
	_card_box.size = Vector2(width, height)
	_card_box.position = ((area - _card_box.size) / 2.0).round()

#endregion


#region STATE

func _is_local() -> bool:
	"""Online, every player has a camera with this panel: only the local player's one is used"""
	return not (current_scene is LevelOnline) or player_id == ClientManager.my_peer_id


func _is_training() -> bool:
	return current_scene is LevelOffline


func is_open() -> bool:
	return _menu.visible


func is_camera_locked() -> bool:
	return _camera_button.button_pressed


func toggle_camera_lock() -> bool:
	"""Like a click on the camera button. Returns whether it is now on"""
	_camera_button.button_pressed = not _camera_button.button_pressed
	return is_camera_locked()


func _update_hud() -> void:
	if not is_node_ready():
		return
	var show_hud := _is_local() and not is_open() and not is_match_over
	_hud.visible = show_hud
	_camera_button.visible = show_hud
	_pause_button.visible = show_hud and Settings.get_value("show_pause_button")  # Esc / double tap always work
	for dot in _lives_box.get_children():
		dot.queue_free()
	_lives_box.visible = LevelManager.is_ranked_mode
	_difficulty_label.visible = ClientManager.is_friends_session
	_difficulty_label.text = LocalizationManager.get_text(FriendsSession.difficulty_label_key(FriendsSession.difficulty))
	if LevelManager.is_ranked_mode:
		var label := Label.new()
		label.text = LocalizationManager.get_text("hud_lives")
		label.theme_type_variation = "MutedLabel"
		_lives_box.add_child(label)
		for i in LevelManager.starting_bonus_life_amount:
			var dot := TextureRect.new()
			var available := i < LevelManager.bonus_life_amount
			dot.texture = LobbyStyle.dot_texture(22, colors.accent if available else Color(colors.text, 0.25))
			dot.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			_lives_box.add_child(dot)
	_relayout()


func _show_view(view: View) -> void:
	_view = view
	_stage.visible = view == View.END
	_tiles.visible = view == View.END and (has_win or not _is_training())
	_goal.visible = view == View.END and _has_goal()
	_hearts.visible = LevelManager.is_ranked_mode and (view == View.PAUSE or (view == View.END and not has_win))
	_buttons.visible = view == View.PAUSE or view == View.END
	_confirm_row.visible = view == View.CONFIRM
	_volume_box.visible = view == View.VOLUME
	continue_button.visible = view == View.PAUSE
	volume_button.visible = view == View.PAUSE
	next_level_button.visible = view == View.END and has_win
	var can_restart: bool = ClientManager.is_host or _is_training()
	retry_button.disabled = not can_restart
	next_level_button.disabled = not can_restart
	back_button.disabled = false
	_refresh_texts()
	_relayout()
	_focus_menu.call_deferred()  # Once the menu is open and the view is complete


func _refresh_texts() -> void:
	"""Title, numbers and info for the current view (also after a language change)"""
	_fill_hearts()
	match _view:
		View.PAUSE:
			_title.text = LocalizationManager.get_text("pause_title")
			_info.text = LocalizationManager.get_text("option_current_moves", [LevelManager.current_moves_count])
		View.CONFIRM:
			_title.text = LocalizationManager.get_text("confirm_restart" if pending_action == "retry" else "confirm_exit")
		View.VOLUME:
			_title.text = LocalizationManager.get_text("options_title")
		View.END:
			_title.text = LocalizationManager.get_text("option_you_won" if has_win else "option_you_lost")
			_fill_end()
	_info.visible = (_view == View.PAUSE or _view == View.END) and _info.text != ""


func _fill_hearts() -> void:
	_clear(_hearts)
	for i in LevelManager.starting_bonus_life_amount:
		var left := i < LevelManager.bonus_life_amount
		_hearts.add_child(LobbyStyle.picture(LobbyStyle.heart_icon(Color("ff6f9c") if left else colors.text, left), 30))


func _fill_end() -> void:
	"""End of match: what counts in this mode, big, and what to do next"""
	_clear(_tiles)
	if LevelManager.is_ranked_mode and _win_strike >= 0:
		_add_tile("end_streak", _win_strike)
	if has_win:
		_add_tile("end_moves", LevelManager.current_moves_count)
	if not LevelManager.is_ranked_mode and not _is_training():
		_add_tile("stats_levels_completed", ClientManager.get_levels_completed())
	_goal.text = ""
	if _has_goal() and _ranked_board.get("success", false):
		_goal.text = LeaderboardPanel.goal_after_match(_ranked_board, ClientManager.user_data, _win_strike)
	_info.text = "" if has_win or LevelManager.is_ranked_mode else LocalizationManager.get_text("info_tip")


func _add_tile(caption_key: String, value: int) -> void:
	"""The first number is the one that matters: accent colour"""
	var color: Color = colors.text if _tiles.get_child_count() > 0 else colors.accent
	_tiles.add_child(LobbyStyle.stat_tile(colors, str(value), LocalizationManager.get_text(caption_key), 60, color))


func _has_goal() -> bool:
	"""Its line is there from the start, so that the buttons do not move when the leaderboard arrives"""
	return LevelManager.is_ranked_mode and ClientManager.is_logged_in and _win_strike >= 0


func _load_goal() -> void:
	"""Not awaited: without an answer the panel shows the streak alone"""
	_ranked_board = await fetch_ranked.call()
	if _view == View.END:
		_fill_end()


func _clear(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func update_all_texts() -> void:
	continue_button.text = LocalizationManager.get_text("menu_continue")
	next_level_button.text = LocalizationManager.get_text("menu_next_level")
	retry_button.text = LocalizationManager.get_text("menu_retry")
	volume_button.text = LocalizationManager.get_text("menu_volume")
	back_button.text = LocalizationManager.get_text("menu_back")
	yes_button.text = LocalizationManager.get_text("menu_yes")
	no_button.text = LocalizationManager.get_text("menu_no")
	close_volume_button.text = LocalizationManager.get_text("menu_back")
	_pause_button.tooltip_text = LocalizationManager.get_text("hud_pause_hint")
	_camera_button.tooltip_text = LocalizationManager.get_text("hud_camera_hint")
	_shown_moves = -1
	_update_hud()
	_refresh_texts()
	if _view == View.VOLUME and is_open():
		AudioOptionsManager.create_options_ui(_volume_sliders, false)

#endregion


#region OPEN / CLOSE

func _is_menu_event(event: InputEvent) -> bool:
	"""Esc and Start open and close the menu, B only closes it"""
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START:
		return true
	return event.is_action_pressed("ui_cancel") and (is_open() or not event is InputEventJoypadButton)


func _focus_menu() -> void:
	"""Used with the keys: start from the first button"""
	if KeyNavigation.active and is_open():
		KeyNavigation.focus_first(_card)

func toggle_menu() -> void:
	if not is_open():
		display_option_panel()
	elif _view == View.VOLUME:
		hide_volume_options()
	else:
		hide_panel()


func display_option_panel() -> void:
	_show_view(View.PAUSE)
	show_panel()


func show_panel() -> void:
	_menu.show()
	GlobalVariables.is_option_panel_open = true
	_update_hud()


func hide_panel(play_sound: bool = true) -> void:
	if play_sound:
		AudioManager.play_ui_sound("click")
	_menu.hide()
	GlobalVariables.is_option_panel_open = false
	GlobalVariables.last_option_panel_close_time = Time.get_ticks_msec() / 1000.0
	_update_hud()


func handle_double_tap(tap_position: Vector2) -> bool:
	"""Second tap within DOUBLE_TAP_SECONDS and DOUBLE_TAP_DISTANCE of the first one toggles the menu"""
	var now := Time.get_ticks_msec() / 1000.0
	var is_double := tap_count == 1 and now - last_tap_time <= DOUBLE_TAP_SECONDS \
		and tap_position.distance_to(last_tap_position) <= DOUBLE_TAP_DISTANCE
	last_tap_time = now
	if is_double and not is_match_over:
		toggle_menu()
		tap_count = 0
		return true
	tap_count = 1
	last_tap_position = tap_position
	return false

#endregion


#region ACTIONS

func _on_retry_button_pressed() -> void:
	AudioManager.play_ui_sound("click")
	if is_match_over and not has_win:
		_execute_retry_action()  # Lost: no confirmation needed
	else:
		show_confirmation("retry")


func _on_back_button_pressed() -> void:
	AudioManager.play_ui_sound("click")
	show_confirmation("back")


func show_confirmation(action: String) -> void:
	pending_action = action
	_show_view(View.CONFIRM)


func _on_yes_button_pressed() -> void:
	AudioManager.play_ui_sound("click")
	match pending_action:
		"retry":
			_execute_retry_action()
		"back":
			_execute_back_action()
	pending_action = ""


func _on_no_button_pressed() -> void:
	AudioManager.play_ui_sound("click")
	pending_action = ""
	_show_view(View.END if is_match_over else View.PAUSE)


func _execute_retry_action() -> void:
	retry_button.disabled = true
	continue_button.disabled = true
	next_level_button.disabled = true
	yes_button.disabled = true
	if current_scene is LevelOnline:
		ClientManager.notify_retry()
	elif current_scene is LevelOffline:
		LevelManager.has_retried = true
		LevelManager.wipe_player_list()
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.loading_screen_path)


func _execute_back_action() -> void:
	back_button.disabled = true
	yes_button.disabled = true
	if current_scene is LevelOnline:
		ClientManager.handle_exit()
	elif current_scene is LevelOffline:
		LevelManager.wipe_player_list()
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.start_menu_path)


func _on_next_level_button_pressed() -> void:
	AudioManager.play_ui_sound("click")
	next_level_button.disabled = true
	retry_button.disabled = true
	if current_scene is LevelOnline:
		ClientManager.notify_continue()
	elif current_scene is LevelOffline:
		LevelManager.wipe_player_list()
		get_tree().call_deferred("change_scene_to_file", GlobalVariables.loading_screen_path)


func display_end_game(has_win_local: bool, win_strike: int = -1) -> void:
	if is_match_over:
		if _win_strike < 0 and win_strike >= 0:  # A fall ends the match here before the server's answer with the streak
			_set_win_strike(win_strike)
			_show_view(_view)
		return
	is_match_over = true
	has_win = has_win_local
	AudioManager.win_streak = AudioManager.win_streak + 1 if has_win else 0  # Ranked: the server's one, below
	_set_win_strike(win_strike)
	GlobalVariables.is_option_panel_open = true  # Nobody moves any more
	_update_hud()
	for finale in get_tree().get_nodes_in_group(PlayerFinale.PLAYING):
		await finale.finished  # Online the server's answer comes while the player is still on the stairs or in the water
	_stage.show_characters([PlayerSkins.selected()], IceStage.Pose.CELEBRATE if has_win else IceStage.Pose.FALLEN, _skin_style())
	if not has_win:
		AudioManager.play_game_sfx("game_over")
	_show_view(View.END)
	show_panel()


func _set_win_strike(win_strike: int) -> void:
	_win_strike = win_strike
	if win_strike >= 0:
		AudioManager.win_streak = win_strike
		if has_win and ClientManager.is_logged_in:
			AudioManager.play_record(win_strike, int(ClientManager.user_data.get("bestScore", 0)))
	if _has_goal():
		_load_goal()


func _skin_style() -> int:
	"""The colours worn in this match: the alternative ones when the partner has the same character"""
	for player in LevelManager.player_list:
		if is_instance_valid(player) and player.my_id == ClientManager.my_peer_id:
			return player.skin_style
	return 1


func _on_volume_button_pressed() -> void:
	AudioManager.play_ui_sound("click")
	show_volume_options()


func show_volume_options() -> void:
	AudioOptionsManager.load_saved_volume_settings()
	AudioOptionsManager.setup_volume_controls()
	AudioOptionsManager.update_slider_values()
	_show_view(View.VOLUME)
	AudioOptionsManager.create_options_ui(_volume_sliders, false)
	_relayout()
	show_panel()


func hide_volume_options() -> void:
	AudioManager.play_ui_sound("click")
	_show_view(View.END if is_match_over else View.PAUSE)

#endregion
