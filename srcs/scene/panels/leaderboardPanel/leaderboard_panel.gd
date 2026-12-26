class_name LeaderboardPanel
extends VBoxContainer
## Lobby sheet "Leaderboards", two tabs with the same layout: Ranked (best streak) and Career (levels completed).
## The first three stand on an ice podium with their character, the others are in a list that scrolls, and the
## player's own place stays at the bottom with the next goal and a Play button (or an invitation to log in).
## Players with the same score share the position, so the goal is always one more than the closest higher score.

signal play_pressed
signal login_pressed

const BOARDS := {  # Tab text, score in the leaderboard's rows, the same score in ClientManager.user_data
	"ranked": {"tab": "game_ranked_leaderboard", "score": "best_score", "own": "bestScore"},
	"levels": {"tab": "game_levels_leaderboard", "score": "map_completed", "own": "mapsCompleted"},
}
const ROWS := 50
const STEPS := [  # Gold, silver, bronze
	{"color": Color("ffc94d"), "width": 162.0, "height": 98.0, "character": 92.0, "score": 30},
	{"color": Color("d5e3ee"), "width": 146.0, "height": 82.0, "character": 84.0, "score": 26},
	{"color": Color("e8a56c"), "width": 146.0, "height": 70.0, "character": 78.0, "score": 26},
]
const PODIUM_ORDER := [1, 0, 2]  # From the left
const EDGE := 8  # Coloured top edge of a step
const STEP_PADDING := Vector2(6, EDGE + 5)  # From the corner of a step to its texts
const FEET := 5.0  # How far a character stands into the edge
const CROWN := Vector2(32, 22)
const HEAD_REGION := Rect2(11.5, 1.5, 25, 25)
const SCROLL_SPEED := 700.0  # Pixels per second, with keys or a gamepad

var theme_name := ArtPalette.current_theme()  # The lobby sets its own
var fetch: Callable = _fetch  # board -> {success, leaderboard, me}; tests and screenshots replace it

var _board := "ranked"
var _data := {}  # Last answer, {} while loading
var _request := 0  # Only the answer to the last request is shown
var _colors: Dictionary
var _tabs := HBoxContainer.new()
var _tab_buttons := {}  # board -> Button
var _podium_box := VBoxContainer.new()  # Podium and the ice under it
var _podium := HBoxContainer.new()
var _ice := ColorRect.new()
var _list := TouchScroll.new()
var _list_rows := VBoxContainer.new()
var _message_box := VBoxContainer.new()  # In place of the list: loading, error, nobody after the podium
var _message := Label.new()
var _retry := Button.new()
var _me := PanelContainer.new()


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	_tabs.add_theme_constant_override("separation", 6)
	add_child(_tabs)
	var group := ButtonGroup.new()
	for board in BOARDS:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.theme_type_variation = "SegmentButton"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func(): if board != _board: show_board(board))
		_tabs.add_child(button)
		_tab_buttons[board] = button

	_podium_box.add_theme_constant_override("separation", 0)
	add_child(_podium_box)
	_podium.alignment = BoxContainer.ALIGNMENT_CENTER
	_podium.add_theme_constant_override("separation", 6)
	_podium_box.add_child(_podium)
	_ice.custom_minimum_size.y = 3
	_podium_box.add_child(_ice)

	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.draw_focus_border = true
	_list.gui_input.connect(_on_list_input)
	_list.get_v_scroll_bar().changed.connect(_update_list_focus)
	_list_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_rows.add_theme_constant_override("separation", 5)
	_list.add_child(_list_rows)
	add_child(_list)

	_message_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_message_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_message.theme_type_variation = "MutedLabel"
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_box.add_child(_message)
	_retry.theme_type_variation = "PrimaryButton"
	_retry.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_retry.pressed.connect(func(): show_board(_board))
	_message_box.add_child(_retry)
	add_child(_message_box)
	add_child(_me)


func _ready() -> void:
	LocalizationManager.language_changed.connect(func(_language): _render())
	GameAPI.login_completed.connect(func(_success, _user, _auto): if is_inside_tree(): show_board(_board))


func _process(delta: float) -> void:
	var direction := Input.get_axis("ui_up", "ui_down")
	if direction != 0.0 and _list.has_focus():
		_list.scroll_vertical += roundi(direction * SCROLL_SPEED * delta)


#region DATA

func show_board(board: String) -> void:
	"""Load and show a leaderboard: "ranked" or "levels" """
	_board = board
	for key in _tab_buttons:
		_tab_buttons[key].set_pressed_no_signal(key == board)
	_data = {}
	_render()
	_request += 1
	var request := _request
	var data: Dictionary = await fetch.call(board)
	if request != _request:
		return  # Another tab was opened meanwhile
	_data = data
	_render()
	if data.success:
		_play_entrance()


func _fetch(board: String) -> Dictionary:
	if board == "levels":
		return await GameAPI.get_levels_leaderboard(ROWS)
	return await GameAPI.get_leaderboard(ROWS)


static func rows_of(leaderboard: Array, score_key: String) -> Array:
	"""The API's rows as {username, skin, score, position}. The position comes from the scores: older servers
	give players with the same Career score different ones."""
	var rows := []
	for player in leaderboard:
		var score := int(player.get(score_key, 0))
		if score <= 0:
			continue
		var tied: bool = not rows.is_empty() and rows[-1].score == score
		rows.append({
			"username": str(player.get("username", "?")),
			"skin": str(player.get("skin", "")),
			"score": score,
			"position": rows[-1].position if tied else rows.size() + 1,
		})
	return rows


static func standing(rows: Array, me: Dictionary, own: Dictionary) -> Dictionary:
	"""The player's place: {position (0 = unknown or none), score, next (closest player with a higher score, or {}),
	shared (first together with others)}. me is the server's answer; older servers do not send it, then own
	({username, score, position}) and the rows say as much as they can."""
	var place := {"position": own.position, "score": own.score, "next": {}}
	if not me.is_empty():
		place = {"position": me.position if me.position else 0, "score": me.score, "next": me.next if me.next else {}}
	else:
		for row in rows:
			if row.username == own.username:
				place.position = row.position
				place.score = row.score
		for row in rows:
			if row.score > place.score:
				place.next = row  # Ends on the lowest one above the player
	place.shared = place.position == 1 and rows.size() > 1 and rows[1].position == 1
	return place


static func goal_after_match(data: Dictionary, user: Dictionary, streak: int) -> String:
	"""The next Ranked goal at the end of a match, from the leaderboard's answer. The server may not have saved a streak
	just won yet: then the player is moved up in the rows first"""
	var own := {"username": user.get("username", ""), "score": user.get("bestScore", 0), "position": 0}
	var place := standing(rows_of(data.leaderboard, "best_score"), data.me, own)
	if streak > place.score:
		var next: Dictionary = place.next
		var players: Array = data.leaderboard.filter(func(player): return player.username != own.username)
		players.append({"username": own.username, "best_score": streak})
		players.sort_custom(func(a, b): return a.best_score > b.best_score)
		place = standing(rows_of(players, "best_score"), {}, own)
		if next.get("score", 0) > streak:
			place.next = next  # Closer than the listed players
	return goal("ranked", place)


static func goal(board: String, place: Dictionary) -> String:
	"""What to do next. Passing somebody takes one more than their score."""
	if place.score <= 0:
		return LocalizationManager.get_text("leaderboard_%s_enter" % board)
	if place.next.is_empty():
		if not place.shared:
			return LocalizationManager.get_text("leaderboard_first")
		return LocalizationManager.get_text("leaderboard_%s_tied" % board, [place.score + 1] if board == "ranked" else [])
	var target: int = place.next.score + 1
	if board == "ranked":
		return LocalizationManager.get_text("leaderboard_goal_ranked", [target, place.next.username])
	var missing: int = target - place.score
	if missing == 1:
		return LocalizationManager.get_text("leaderboard_goal_level", [place.next.username])
	return LocalizationManager.get_text("leaderboard_goal_levels", [missing, place.next.username])

#endregion

#region LAYOUT

func _render() -> void:
	_colors = LobbyStyle.colors(theme_name)
	for board in _tab_buttons:
		_tab_buttons[board].text = _t(BOARDS[board].tab)
	_ice.color = _colors.ice_light
	_retry.text = _t("menu_retry")
	for container in [_podium, _list_rows, _me]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()

	var loading := _data.is_empty()
	var failed: bool = not loading and not _data.success
	var rows := [] if loading or failed else rows_of(_data.leaderboard, BOARDS[_board].score)
	_podium_box.visible = not failed
	if not failed:
		_podium.custom_minimum_size.y = CROWN.y + STEPS[0].character - FEET + STEPS[0].height * maxf(1.0, Settings.text_scale())
		for index in PODIUM_ORDER:
			_podium.add_child(_step(rows[index]) if index < rows.size() else _free_step(index, loading))
	for row in rows.slice(3):
		_list_rows.add_child(_row(row))
	_list.visible = rows.size() > 3
	_list.scroll_vertical = 0
	_message_box.visible = not _list.visible
	_retry.visible = failed
	var message := "leaderboard_%s_desc" % _board
	if loading:
		message = "leaderboard_loading"
	elif failed:
		message = "leaderboard_error"
	elif rows.is_empty():
		message = "leaderboard_empty"
	_message.text = _t(message)
	_me.visible = not loading and not failed
	if _me.visible:
		_fill_me(rows)


func _step(row: Dictionary) -> Control:
	"""A podium step with its player on it. The medal is the position's: players with the same score get the same one"""
	var medal: Dictionary = STEPS[row.position - 1]
	var step := _step_box(medal, medal.color)
	var texts: VBoxContainer = step.get_node("Texts")
	var name_label := LobbyStyle.label(row.username, 18, _colors.accent if _is_me(row) else _colors.text)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	LobbyStyle.fit(name_label, 18, 13)
	texts.add_child(name_label)
	var score := LobbyStyle.label(str(row.score), medal.score, medal.color)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	texts.add_child(score)
	_stand(step, medal, _skin_of(row), Color.WHITE)
	if row.position == 1:
		var crown := LobbyStyle.picture(LobbyStyle.crown_icon(medal.color, _colors.background), 0)
		crown.size = CROWN
		crown.position = _above_step(medal, CROWN, medal.character - FEET)
		step.get_node("Stand").add_child(crown)
	return step


func _free_step(index: int, loading: bool) -> Control:
	"""A step nobody has taken: the shadow of a character and an invitation"""
	var medal: Dictionary = STEPS[index]
	var step := _step_box(medal, Color(medal.color, 0.45))
	if not loading:
		for text in ["leaderboard_free", "leaderboard_take"]:
			var label := LobbyStyle.label(_t(text), 18, _colors.text if text == "leaderboard_free" else medal.color)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			LobbyStyle.fit(label, 18, 13)
			step.get_node("Texts").add_child(label)
	_stand(step, medal, PlayerSkins.SKINS[index], Color(0, 0, 0, 0.35))
	return step


func _step_box(medal: Dictionary, edge: Color) -> PanelContainer:
	"""A block of ice with a coloured edge. "Stand" holds what is on top of it, drawn in front of the edge"""
	var step := LobbyStyle.ice_block(_colors, edge, EDGE, STEP_PADDING.x, STEP_PADDING.y)
	step.custom_minimum_size = Vector2(medal.width, medal.height * maxf(1.0, Settings.text_scale()))
	step.size_flags_vertical = Control.SIZE_SHRINK_END
	var texts := VBoxContainer.new()
	texts.name = "Texts"
	texts.add_theme_constant_override("separation", -2)
	step.add_child(texts)
	var top := Control.new()
	top.name = "Stand"
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	step.add_child(top)
	return step


func _stand(step: Control, medal: Dictionary, skin: String, tint: Color) -> void:
	"""Put a character on a step"""
	var character := LobbyStyle.picture(SkinMenu.crop(skin, 1, IceStage.CHARACTER_REGION), 0)
	character.name = "Character"
	character.modulate = tint
	character.size = Vector2(medal.character * IceStage.CHARACTER_REGION.size.x / IceStage.CHARACTER_REGION.size.y, medal.character)
	character.position = _above_step(medal, character.size, -FEET)
	step.get_node("Stand").add_child(character)


func _above_step(medal: Dictionary, picture_size: Vector2, height: float) -> Vector2:
	"""Position in "Stand" of a picture centred on a step, its bottom at a height over the step's top"""
	return Vector2((medal.width - picture_size.x) / 2.0, -height - picture_size.y) - STEP_PADDING


func _row(row: Dictionary) -> Control:
	"""A line of the list, from the fourth player on"""
	var box := PanelContainer.new()
	var own := _is_me(row)
	box.add_theme_stylebox_override("panel", LobbyStyle.box(Color(_colors.ice_light, 0.1), 12, 14, 3, _colors.accent, 2 if own else 0))
	var line := HBoxContainer.new()
	box.add_child(line)
	var position_label := LobbyStyle.label(str(row.position), 20, _colors.ice_light)
	position_label.custom_minimum_size.x = 28
	line.add_child(position_label)
	line.add_child(_head(_skin_of(row), 36))
	var name_label := LobbyStyle.label(row.username, 20, _colors.accent if own else _colors.text, LobbyStyle.WEIGHT_REGULAR)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	LobbyStyle.fit(name_label, 20, 15)
	line.add_child(name_label)
	line.add_child(LobbyStyle.label(str(row.score), 22, _colors.text))
	return box


func _fill_me(rows: Array) -> void:
	"""The player's own place, always visible: position, score, next goal, Play; or an invitation to log in"""
	_me.add_theme_stylebox_override("panel", LobbyStyle.box(LobbyStyle.block_color(_colors), 14, 13, 8, _colors.accent, 2))
	var line := HBoxContainer.new()
	_me.add_child(line)
	var title := _t("leaderboard_login")
	var subtitle := _t("leaderboard_login_hint")
	if ClientManager.is_logged_in:
		var user := ClientManager.user_data
		var place := standing(rows, _data.get("me", {}), {
			"username": user.get("username", ""),
			"score": user.get(BOARDS[_board].own, 0),
			"position": user.get("rank", 0) if _board == "ranked" else 0,
		})
		title = _t("leaderboard_unranked")
		if place.score > 0:
			title = LocalizationManager.get_text("leaderboard_%s_score" % _board, [place.score])
			if place.position > 0:
				line.add_child(LobbyStyle.label(LocalizationManager.get_text("leaderboard_rank", [place.position]), 26, _colors.accent))
		subtitle = goal(_board, place)
	line.add_child(_head(PlayerSkins.selected(), 48))
	var texts := VBoxContainer.new()
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 0)
	line.add_child(texts)
	var title_label := LobbyStyle.label(title, 20, _colors.text)
	LobbyStyle.fit(title_label, 20, 15)
	texts.add_child(title_label)
	var subtitle_label := LobbyStyle.label(subtitle, 18, Color(_colors.text, 0.88), LobbyStyle.WEIGHT_REGULAR)
	LobbyStyle.fit(subtitle_label, 18, 14)
	texts.add_child(subtitle_label)
	var button := Button.new()
	button.name = "Action"
	button.theme_type_variation = "PrimaryButton"
	button.add_theme_font_size_override("font_size", Settings.font_size(19))
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.text = _t("leaderboard_play" if ClientManager.is_logged_in else "account_login")
	button.pressed.connect((play_pressed if ClientManager.is_logged_in else login_pressed).emit)
	line.add_child(button)


func _play_entrance() -> void:
	"""The characters hop onto the podium, the winner last (not with the particle effects off)"""
	if not is_inside_tree() or not Settings.particles_enabled():
		return
	for place in 3:
		var character: Control = _podium.get_child(PODIUM_ORDER.find(place)).get_node("Stand/Character")
		var landing := character.position.y
		var alpha := character.modulate.a
		character.position.y = landing - 26
		character.modulate.a = 0.0
		var tween := character.create_tween().set_parallel()
		tween.tween_property(character, "position:y", landing, 0.35).set_delay((2 - place) * 0.1) \
			.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tween.tween_property(character, "modulate:a", alpha, 0.15).set_delay((2 - place) * 0.1)

#endregion

#region KEYBOARD AND GAMEPAD

func _update_list_focus() -> void:
	"""The list takes the focus only when there is something to scroll"""
	var bar := _list.get_v_scroll_bar()
	_list.focus_mode = Control.FOCUS_ALL if bar.max_value > bar.page else Control.FOCUS_NONE


func _on_list_input(event: InputEvent) -> void:
	"""With the focus, up and down scroll (_process) and move on to the next control only from the ends"""
	var bar := _list.get_v_scroll_bar()
	if (event.is_action("ui_up") and bar.value > 0) or (event.is_action("ui_down") and bar.value < bar.max_value - bar.page):
		_list.accept_event()

#endregion

#region HELPERS

func _t(key: String) -> String:
	return LocalizationManager.get_text(key)


func _is_me(row: Dictionary) -> bool:
	return ClientManager.is_logged_in and row.username == ClientManager.user_data.get("username", "")


func _skin_of(row: Dictionary) -> String:
	"""The player's own skin is the one worn now, whatever the server knows"""
	return PlayerSkins.selected() if _is_me(row) else PlayerSkins.known(row.skin)


func _head(skin: String, size_px: float) -> TextureRect:
	return LobbyStyle.picture(SkinMenu.crop(skin, 1, HEAD_REGION), size_px)

#endregion
