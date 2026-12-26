extends RefCounted
# Leaderboard sheet: positions and goals (ties, first, no score, servers that do not send "me"), what it shows for
# every state, keyboard, and what GameAPI makes of the server's answers. Run through tests/run_tests.gd.

var failures := 0
var tree: SceneTree
var lobby: Control
var panel: LeaderboardPanel
var answer := {}  # What the fake API returns


func run() -> int:
	tree = Engine.get_main_loop()
	var saved := [ClientManager.is_logged_in, ClientManager.user_data, LocalizationManager.current_language]
	LocalizationManager.current_language = "en"
	_test_rows()
	_test_goals()
	lobby = load(GlobalVariables.start_menu_path).instantiate()
	lobby.preview_status = 1  # ONLINE, no network
	lobby.show_friends = true
	tree.root.add_child(lobby)
	panel = lobby.leaderboard_panel
	panel.fetch = func(_board): return answer
	await _test_states()
	await _test_late_answer()
	await _test_scrolling()
	await _test_layout()
	lobby.free()
	ClientManager.is_logged_in = saved[0]
	ClientManager.user_data = saved[1]
	LocalizationManager.current_language = saved[2]
	return failures


func _test_rows() -> void:
	var rows := LeaderboardPanel.rows_of([_player("a", 9), _player("b", 7), _player("c", 7), _player("d", 7), _player("e", 2), _player("f", 0)], "best_score")
	check(rows.map(func(row): return row.position) == [1, 2, 2, 2, 5], "same score, same position; no score, no row")
	check(PlayerSkins.known(rows[0].skin) == PlayerSkins.DEFAULT, "older server: default character")


func _test_goals() -> void:
	var rows := LeaderboardPanel.rows_of([_player("a", 9), _player("b", 7), _player("c", 7), _player("d", 4)], "best_score")
	# With the server's answer
	var place := LeaderboardPanel.standing(rows, {"position": 40, "score": 2, "next": {"username": "z", "score": 3}}, _own("me", 0))
	check(place.position == 40 and LeaderboardPanel.goal("ranked", place) == "Reach 4 to pass z", "below the listed players")
	check(LeaderboardPanel.goal("levels", place) == "2 more levels to pass z", "Career counts the missing levels")
	place = LeaderboardPanel.standing(rows, {"position": null, "score": 0, "next": {"username": "z", "score": 3}}, _own("me", 0))
	check(place.position == 0 and LeaderboardPanel.goal("ranked", place) == "Win a Ranked level", "no score yet")
	# Older server: worked out from the rows
	place = LeaderboardPanel.standing(rows, {}, _own("c", 1))
	check(place.position == 2 and place.score == 7 and LeaderboardPanel.goal("ranked", place) == "Reach 10 to pass a", "tied: the rival is the closest higher score")
	place = LeaderboardPanel.standing(rows, {}, _own("d", 4))
	check(LeaderboardPanel.goal("ranked", place) == "Reach 8 to pass c", "one more than the rivals")
	place = LeaderboardPanel.standing(rows, {}, _own("me", 3, 12))
	check(place.position == 12 and LeaderboardPanel.goal("levels", place) == "2 more levels to pass d", "not listed: position of the account")
	place = LeaderboardPanel.standing(rows, {}, _own("a", 9))
	check(LeaderboardPanel.goal("ranked", place) == LocalizationManager.get_text("leaderboard_first"), "first")
	var tied := LeaderboardPanel.rows_of([_player("a", 6), _player("b", 6)], "best_score")
	for board in ["ranked", "levels"]:
		place = LeaderboardPanel.standing(tied, {}, _own("b", 6))
		check(place.position == 1 and LeaderboardPanel.goal(board, place) == {"ranked": "Tied for first: reach 7", "levels": "Tied for first: 1 more level"}[board], "tied for first: " + board)
	check(LeaderboardPanel.goal("levels", {"score": 6, "next": {"username": "z", "score": 6}, "shared": false}) == "1 more level to pass z", "singular")
	check(LeaderboardPanel.standing([], {}, _own("me", 0)).next.is_empty(), "nobody at all")


func _test_states() -> void:
	# Logged out, two players: one free step
	_log_in({})
	await _open([_player("a", 5, "yeti"), _player("b", 3, "dragon")])
	check(_texts(panel._podium).has(LocalizationManager.get_text("leaderboard_free")), "a free step invites")
	check(panel._message.text == LocalizationManager.get_text("leaderboard_ranked_desc") and not panel._list.visible, "nobody after the podium: what is counted")
	check(_texts(panel._me).has(LocalizationManager.get_text("leaderboard_login_hint")), "logged out: invited to log in")
	panel._me.find_child("Action", true, false).pressed.emit()
	check(lobby._sheet_key == "account", "to the account sheet")

	# Logged in: in the list, with the character worn now
	_log_in({"username": "me", "bestScore": 1, "mapsCompleted": 0, "rank": 5})
	await _open([_player("a", 5), _player("b", 4), _player("c", 3), _player("d", 2), _player("me", 1, "")])
	check(panel._list_rows.get_child_count() == 2 and panel._list.visible and not panel._message_box.visible, "from the fourth on in the list")
	check(_texts(panel._me).slice(0, 3) == ["#5", "Your streak: 1", "Reach 3 to pass d"], "own place: %s" % [_texts(panel._me)])
	panel._tab_buttons["levels"].pressed.emit()
	await tree.process_frame
	check(_texts(panel._me).has("Levels completed: 1"), "Career tab: own levels")
	lobby.close_sheet()
	await _open([])
	check(panel._tab_buttons["ranked"].button_pressed and not panel._tab_buttons["levels"].button_pressed, "opens on Ranked again")
	check(panel._message.text == LocalizationManager.get_text("leaderboard_empty") and panel._podium.get_child_count() == 3, "nobody: three free steps")
	panel._me.find_child("Action", true, false).pressed.emit()
	check(lobby._sheet_key == "online", "Play opens the Online sheet")
	check(lobby._sheet_line.visible, "whose header has its line")

	# Error, then Retry
	answer = {"success": false, "error": "", "leaderboard": [], "me": {}}
	lobby.open_sheet("leaderboard")
	await tree.process_frame
	check(panel._retry.visible and not panel._podium_box.visible and not panel._me.visible, "error: message and Retry")
	answer = _answer([_player("a", 5)])
	panel._retry.pressed.emit()
	await tree.process_frame
	check(not panel._retry.visible and _texts(panel._podium).has("a"), "Retry loads it")
	lobby.close_sheet()


func _test_late_answer() -> void:
	"""The answer for a tab left meanwhile is dropped"""
	panel.fetch = func(board):
		if board == "ranked":
			await tree.create_timer(0.2).timeout
		return _answer([_player(board, 5)])
	lobby.open_sheet("leaderboard")
	await tree.process_frame
	check(panel._message.text == LocalizationManager.get_text("leaderboard_loading"), "loading")
	panel._tab_buttons["levels"].pressed.emit()
	await tree.create_timer(0.4).timeout
	check(_texts(panel._podium).has("levels") and not _texts(panel._podium).has("ranked"), "the open tab keeps its own players")
	panel.fetch = func(_board): return answer
	lobby.close_sheet()


func _test_scrolling() -> void:
	"""Only the list scrolls: with a finger, and with the keys, which go on to Play from its end"""
	var players := range(30).map(func(i): return _player("player%d" % i, 100 - i))
	await _open(players)
	await tree.create_timer(0.4).timeout  # Slide-in animation
	var outer: ScrollContainer = lobby._sheet_holder.get_parent()
	var bar := outer.get_v_scroll_bar()
	check(bar.max_value <= bar.page, "the sheet itself fits: %s in %s" % [bar.max_value, bar.page])
	var centre := panel._list.get_global_rect().get_center()
	await _drag(centre, centre - Vector2(0, 150))
	check(panel._list.scroll_vertical > 80, "a finger scrolls the list: %d" % panel._list.scroll_vertical)
	check(panel._me.is_visible_in_tree() and outer.get_global_rect().encloses(panel._me.get_global_rect()), "the own place stays in view")
	panel._list.scroll_vertical = 0
	lobby.enter_menu()
	panel._tab_buttons["ranked"].grab_focus()
	await _key(KEY_DOWN)
	check(tree.root.gui_get_focus_owner() == panel._list, "down from the tabs: the list")
	Input.action_press("ui_down")
	for frame in 10:
		await tree.process_frame
	Input.action_release("ui_down")
	check(panel._list.scroll_vertical > 0 and panel._list.has_focus(), "down scrolls it")
	panel._list.scroll_vertical = 100000
	await tree.process_frame
	await _key(KEY_DOWN)
	check(tree.root.gui_get_focus_owner() == panel._me.find_child("Action", true, false), "down from its end: Play")
	await _key(KEY_UP)
	panel._list.scroll_vertical = 0
	await tree.process_frame
	await _key(KEY_UP)
	check(tree.root.gui_get_focus_owner() in panel._tab_buttons.values(), "up from its top: the tabs")
	lobby.leave_menu()
	lobby.close_sheet()


func _test_layout() -> void:
	"""Every language fits with the largest text and the longest names"""
	var text_size: int = Settings._values.text_size
	Settings._values.text_size = 2
	var longest := "W".repeat(20)
	_log_in({"username": longest, "bestScore": 1, "mapsCompleted": 1, "rank": 5})
	for language in LocalizationManager.LANGUAGES:
		LocalizationManager.current_language = language
		await _open([_player("a" + longest.left(19), 2000), _player("b" + longest.left(19), 1999), _player("c", 1998), _player("d" + longest.left(19), 1997), _player(longest, 1)])
		await tree.process_frame
		check(panel.get_combined_minimum_size().x <= 486, "%s: as wide as the sheet (%s)" % [language, panel.get_combined_minimum_size()])
		check(panel._list.size.y > 45, "%s: room for the list: %s" % [language, panel._list.size.y])
		lobby.close_sheet()
	# The player's own row: nothing cut, in every situation (names can be, the ones here are of a common length)
	for size in [1, 2]:
		Settings._values.text_size = size
		for language in LocalizationManager.LANGUAGES:
			LocalizationManager.current_language = language
			for own in [{}, {"username": "none"}, {"username": "Marta_ice"}, {"username": "Nico"}]:
				_log_in(own)
				for tied in [true, false]:
					await _open([_player("Marta_ice", 34), _player("Nico", 34 if tied else 30)])
					for board in ["ranked", "levels"]:
						panel.show_board(board)
						await tree.process_frame
						for label in panel._me.find_children("*", "Label", true, false):
							var width: float = label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
							check(width <= label.size.x + 1, "%s, text size %d: cut: %s" % [language, size, label.text])
	Settings._values.text_size = text_size


#region HELPERS

func _player(username: String, score: int, skin := "") -> Dictionary:
	var player := {"username": username, "best_score": score, "map_completed": score, "position": 1}
	if skin != "":
		player.skin = skin
	return player


func _own(username: String, score: int, position := 0) -> Dictionary:
	return {"username": username, "score": score, "position": position}


func _answer(players: Array) -> Dictionary:
	return {"success": true, "leaderboard": players, "me": {}}


func _log_in(user: Dictionary) -> void:
	ClientManager.is_logged_in = not user.is_empty()
	ClientManager.user_data = user


func _open(players: Array) -> void:
	answer = _answer(players)
	if lobby._sheet_key == "leaderboard":
		lobby.close_sheet()
	lobby.open_sheet("leaderboard")
	await tree.process_frame


func _texts(root: Node) -> Array:
	return root.find_children("*", "Label", true, false).map(func(label): return label.text)


func _key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)
		await tree.process_frame
		await tree.process_frame


func _drag(from: Vector2, to: Vector2) -> void:
	_touch(from, true)
	await tree.process_frame
	for step in 10:
		var event := InputEventScreenDrag.new()
		event.position = tree.root.get_final_transform() * from.lerp(to, (step + 1) / 10.0)
		event.relative = tree.root.get_final_transform().basis_xform((to - from) / 10.0)
		Input.parse_input_event(event)
		await tree.process_frame
	_touch(to, false)
	await tree.process_frame


func _touch(position: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = tree.root.get_final_transform() * position
	event.pressed = pressed
	Input.parse_input_event(event)


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)

#endregion
