extends RefCounted
# End of match (OptionPanel): what it shows in every mode, the next Ranked goal arriving later or never, the streak that
# comes after a local fall, texts and buttons that fit in every language. Run through tests/run_tests.gd.

const SCREEN := Vector2i(1152, 648)

var failures := 0
var tree: SceneTree
var level := LevelOffline.new()  # Never in the tree: only its type matters


func run() -> int:
	tree = Engine.get_main_loop()
	var saved := [ClientManager.is_logged_in, ClientManager.user_data, ClientManager.is_host, ClientManager.is_friends_session,
		LevelManager.is_ranked_mode, LevelManager.bonus_life_amount, LevelManager.current_moves_count, LocalizationManager.current_language, Settings._values.text_size]
	LocalizationManager.current_language = "en"
	LevelManager.current_moves_count = 7
	_test_goal_after_match()
	await _test_modes()
	await _test_goal()
	await _test_layout()
	ClientManager.is_logged_in = saved[0]
	ClientManager.user_data = saved[1]
	ClientManager.is_host = saved[2]
	ClientManager.is_friends_session = saved[3]
	LevelManager.is_ranked_mode = saved[4]
	LevelManager.bonus_life_amount = saved[5]
	LevelManager.current_moves_count = saved[6]
	LocalizationManager.current_language = saved[7]
	Settings._values.text_size = saved[8]
	level.free()
	return failures


func _test_goal_after_match() -> void:
	var data := _board([["a", 9], ["b", 7], ["me", 6]])
	check(_goal(data, 6, 6) == "Reach 8 to pass b", "the closest higher streak")
	check(_goal(data, 6, 2) == "Reach 8 to pass b", "a short streak: what counts is the best one")
	check(_goal(data, 6, 7) == "Reach 10 to pass a", "a win not saved by the server yet: tied with b, the next one is a")
	check(_goal(data, 6, 9) == "Tied for first: reach 10", "just tied for first")
	check(_goal(data, 6, 10) == LocalizationManager.get_text("leaderboard_first"), "just first")
	data.me = {"position": 80, "score": 2, "next": {"username": "z", "score": 5}}
	check(_goal(data, 2, 3) == "Reach 6 to pass z", "below the listed players: the server's rival")
	check(_goal(_board([]), 0, 0) == "Win a Ranked level", "no streak yet")


func _test_modes() -> void:
	LevelManager.is_ranked_mode = false
	var panel := await _open_panel(level)  # Training
	panel.display_end_game(true)
	check(_tiles(panel) == ["7", "Moves"], "Training won: the moves: %s" % [_tiles(panel)])
	check(panel._stage.visible and panel._stage._pose == IceStage.Pose.CELEBRATE and panel._title.text == "You won!", "the character celebrates")
	check(panel.next_level_button.visible and not panel.next_level_button.disabled, "Next level")
	panel.retry_button.pressed.emit()
	check(panel._view == OptionPanel.View.CONFIRM and not panel._stage.visible and not panel._tiles.visible, "Retry asks first, on the plain card")
	panel.no_button.pressed.emit()
	check(panel._stage.visible and panel._tiles.visible, "No goes back to the result")
	panel.free()

	panel = await _open_panel(level)
	panel.display_end_game(false)
	check(panel._stage._pose == IceStage.Pose.FALLEN and not panel._tiles.visible and panel._info.visible, "Training lost: in the water, with a tip")
	check(not panel.next_level_button.visible and panel.retry_button.visible, "only Retry and Back")
	panel.free()

	ClientManager.user_data = {"username": "me", "mapsCompleted": 34}
	ClientManager.is_host = false
	panel = await _open_panel(null)  # Career, guest
	panel.display_end_game(true)
	check(_tiles(panel) == ["7", "Moves", "34", "Levels completed"], "Career: moves and levels: %s" % [_tiles(panel)])
	check(panel.next_level_button.disabled and panel.retry_button.disabled and not panel.back_button.disabled, "the guest can only leave")
	panel.free()
	ClientManager.is_host = true

	ClientManager.is_friends_session = true
	ClientManager.friends_levels_completed = 3
	panel = await _open_panel(null)
	panel.display_end_game(false)
	check(_tiles(panel) == ["3", "Levels completed"], "friends: the levels of the session: %s" % [_tiles(panel)])
	panel.free()
	ClientManager.is_friends_session = false

	panel = await _open_panel(level)
	panel.display_option_panel()
	check(not panel._stage.visible and not panel._tiles.visible and not panel._goal.visible and panel._card_box.size.x == OptionPanel.CARD_WIDTH, "the pause menu is the usual card")
	panel.free()


func _test_goal() -> void:
	LevelManager.is_ranked_mode = true
	LevelManager.bonus_life_amount = 0
	ClientManager.is_logged_in = true
	ClientManager.user_data = {"username": "me", "bestScore": 6}
	var panel := await _open_panel(null)
	panel.fetch_ranked = func():
		await tree.create_timer(0.2).timeout
		return _board([["a", 9], ["b", 7], ["me", 6]])
	panel.display_end_game(false)  # The fall ends the match here first
	check(panel._tiles.get_child_count() == 0 and panel._hearts.visible and panel._hearts.get_child_count() == 1, "lost, the streak is not known yet: only the lost life")
	panel.display_end_game(false, 6)  # The server's answer
	check(_tiles(panel) == ["6", "Streak"], "then the streak: %s" % [_tiles(panel)])
	await tree.process_frame
	await tree.process_frame
	var height := panel._card_box.size.y
	check(panel.is_open() and panel._goal.text == "", "open at once, without waiting for the leaderboard")
	await tree.create_timer(0.3).timeout
	check(panel._goal.text == "Reach 8 to pass b", "the goal arrives: " + panel._goal.text)
	check(panel._card_box.size.y == height, "and the buttons do not move")
	panel.free()

	panel = await _open_panel(null)
	panel.fetch_ranked = func(): return {"success": false, "error": "", "leaderboard": [], "me": {}}
	panel.display_end_game(true, 7)
	await tree.process_frame
	check(_tiles(panel) == ["7", "Streak", "7", "Moves"] and panel._goal.text == "", "no leaderboard: the streak alone")
	check(not panel._hearts.visible, "won: no lives")
	panel.free()

	panel = await _open_panel(null)
	panel.fetch_ranked = func():
		await tree.create_timer(0.1).timeout
		return _board([["a", 9]])
	panel.display_end_game(true, 7)
	panel.free()
	await tree.create_timer(0.2).timeout  # The answer finds nobody: no error


func _test_layout() -> void:
	"""The fullest states, with the largest text"""
	var size_before := tree.root.size
	tree.root.size = SCREEN
	Settings._values.text_size = 2
	ClientManager.user_data = {"username": "me", "bestScore": 6, "mapsCompleted": 1234}
	for language in LocalizationManager.LANGUAGES:
		LocalizationManager.current_language = language
		for ranked in [true, false]:
			LevelManager.is_ranked_mode = ranked
			for won in [true, false]:
				var panel := await _open_panel(null)
				panel.fetch_ranked = func(): return _board([["Marta_ice", 98], ["me", 6]])
				panel.display_end_game(won, 88)
				await tree.process_frame
				await tree.process_frame
				var card := panel._card_box.get_global_rect()
				check(Rect2(Vector2.ZERO, SCREEN).encloses(card) and card.grow(1).encloses(panel.back_button.get_global_rect()), "%s: on the screen: %s" % [language, card])
				for label in panel._card.find_children("*", "Label", true, false):
					if label.is_visible_in_tree() and label.autowrap_mode == TextServer.AUTOWRAP_OFF:
						var width: float = label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
						check(width <= label.size.x + 1, "%s: cut: %s" % [language, label.text])
				panel.free()
	tree.root.size = size_before


#region HELPERS

func _open_panel(scene: Node) -> OptionPanel:
	"""A panel as in a level: LevelOffline = Training, null = an online mode"""
	var panel: OptionPanel = load("res://scene/panels/optionPanel/OptionPanel.tscn").instantiate()
	tree.root.add_child(panel)
	panel.current_scene = scene
	await tree.process_frame
	return panel


func _tiles(panel: OptionPanel) -> Array:
	return panel._tiles.find_children("*", "Label", true, false).map(func(label): return label.text)


func _board(players: Array) -> Dictionary:
	return {"success": true, "me": {}, "leaderboard": players.map(func(player): return {"username": player[0], "best_score": player[1]})}


func _goal(data: Dictionary, best: int, streak: int) -> String:
	return LeaderboardPanel.goal_after_match(data, {"username": "me", "bestScore": best}, streak)


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)

#endregion
