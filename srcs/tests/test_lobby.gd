extends RefCounted
# Lobby (StartMenu): the tutorial rink can be solved with the real movement rules and fires its hints,
# the side panels open and close, the offline state points elsewhere. Run through tests/run_tests.gd.

var failures := 0
var tree: SceneTree


func run() -> int:
	tree = Engine.get_main_loop()
	var lobby: Control = load(GlobalVariables.start_menu_path).instantiate()
	lobby.preview_status = 2  # OFFLINE, no network
	lobby.show_friends = true
	lobby.tutorial_done = false
	tree.root.add_child(lobby)
	await tree.process_frame

	check(lobby._slabs.size() == 3, "three main entries")
	check(lobby._offline_banner.visible, "offline banner shown when the backend is down")
	lobby.open_sheet("online")
	check(lobby._sheet_key == "online" and lobby._slabs["online"].button_pressed, "online panel open, its entry lit")
	check(not lobby._skater.should_process_input(), "skater ignores input while a panel is open")
	lobby.open_sheet("quick")
	check(lobby._sheet_key == "quick" and not lobby._slabs["online"].button_pressed, "switch panel")
	lobby.close_sheet()
	check(lobby._sheet_key == "", "panel closed")

	# One leaderboard sheet from the top bar, two tabs
	lobby.open_sheet("leaderboard")
	check(lobby.leaderboard_panel.is_inside_tree() and lobby.leaderboard_panel._tab_buttons["ranked"].button_pressed, "leaderboard opens on Ranked")
	lobby.leaderboard_panel._tab_buttons["levels"].pressed.emit()
	check(lobby.leaderboard_panel._board == "levels", "the Career tab switches leaderboard")
	check(lobby._top_bar_has("game_leaderboard"), "leaderboard button in the top bar")
	check(not lobby.online_menu.get_children().any(func(child): return child is Label and child.text == LocalizationManager.get_text("game_leaderboard")),
		"no leaderboard buttons left in the Online sheet")
	lobby.open_sheet("options")
	check(lobby.settings_panel.is_inside_tree(), "options sheet shows the settings")
	var swipe_button: Button = lobby.settings_panel.find_child("swipe_sensitivity_2", true, false)
	var real_settings: String = Settings.path
	var previous_swipe = Settings.get_value("swipe_sensitivity")
	Settings.path = "user://test_lobby_settings.cfg"
	swipe_button.button_pressed = true
	check(Settings.get_value("swipe_sensitivity") == 2 and Settings.swipe_distance() == Settings.SWIPE_DISTANCES[2], "a settings choice is applied")
	Settings.set_value("swipe_sensitivity", previous_swipe)
	DirAccess.remove_absolute(Settings.path)
	Settings.path = real_settings
	lobby.close_sheet()

	# Tutorial route from the entrance: right (slide), up (snow), left (conveyor up), right (exit)
	var events: Array = []
	lobby._skater.rink_event.connect(func(kind): events.append(kind))
	var expected_stops := [Vector2(22, 8), Vector2(22, 5), Vector2(18, 2), Vector2(21, 2)]
	var moves := [PlayerBase.MoveDirection.RIGHT, PlayerBase.MoveDirection.UP, PlayerBase.MoveDirection.LEFT, PlayerBase.MoveDirection.RIGHT]
	for i in moves.size():
		await move(lobby._skater, moves[i])
		check(lobby._skater.current_grid_position == expected_stops[i], "move %d stops at %s (got %s)" % [i + 1, expected_stops[i], lobby._skater.current_grid_position])
	check(events == ["slide", "snow", "belt", "slide", "exit"], "rink events in order, the conveyor push ends in a slide (got %s)" % [events])
	check(lobby._hint_key == "lobby_hint_exit" and lobby.tutorial_done, "exit hint shown, tutorial done")

	await lobby._skater.finished
	await tree.create_timer(0.6).timeout  # Respawn
	check(lobby._skater.current_grid_position == Vector2(lobby._entrance), "respawned at the entrance")

	# Up to the snow, right over the cracked ice into the hole
	events.clear()
	await move(lobby._skater, PlayerBase.MoveDirection.UP)
	await move(lobby._skater, PlayerBase.MoveDirection.RIGHT)
	check(events == ["snow", "hole"], "snow then hole (got %s)" % [events])
	check(lobby._skater.map_grid[7][16] == "B", "cracked ice broke behind the skater")

	# Character sheet: picking a skin dresses the rink's skater and is remembered
	var previous_skin := PlayerSkins.selected()
	lobby.open_sheet("skin")
	lobby.skin_menu._buttons["penguin"].pressed.emit()
	check(lobby._skater.skin == "penguin" and PlayerSkins.selected() == "penguin", "skin picked, worn and saved")
	check(lobby._sheet_key == "skin" and lobby.skin_menu._name.text == LocalizationManager.get_text("skin_penguin"), "and shown large in the open sheet")
	lobby.close_sheet()
	PlayerSkins.select(previous_skin)

	# Android: the tap that opens the sheet ends after the sheet is open (Godot sends the emulated mouse
	# release, which presses the button, before the touch release). Back closes the sheet before
	# that tap's release reaches the skater: it must not become a swipe from the chip to Back.
	await lobby._skater.finished
	await tree.create_timer(0.6).timeout
	var start_cell: Vector2 = lobby._skater.current_grid_position
	lobby._skater._input(touch(Vector2(900, 40), true))  # Press on the top bar chip, sheet closed
	lobby.open_sheet("skin")  # Mouse release: chip pressed
	lobby._skater._input(touch(Vector2(900, 40), false))  # Touch release, sheet open: ignored
	lobby._sheet_back.pressed.emit()  # Second tap: the mouse release presses Back
	lobby._skater._input(touch(Vector2(1100, 400), false))  # Its touch release, sheet now closed
	await tree.physics_frame
	check(lobby._skater.action_state == PlayerBase.ActionState.IDLE and lobby._skater.current_grid_position == start_cell,
		"closing a sheet by touch does not move the skater")

	# Account sheet: registration asks for the password twice; Delete account has a confirmation step
	var account: AccountPanel = lobby.account_panel
	lobby.open_sheet("account")
	account._show_form(false)
	check(account.confirm_password_line_edit.visible and account.email_line_edit.visible, "registration shows email and confirm password")
	account.username_line_edit.text = "skater_1"
	account.email_line_edit.text = "skater@example.test"
	account.password_line_edit.text = "long enough"
	account.confirm_password_line_edit.text = "long enougH"
	check(account._validation_error() == LocalizationManager.get_text("account_password_mismatch"), "different passwords refused")
	account.confirm_password_line_edit.text = "long enough"
	check(account.terms_box.visible and not account.terms_check.button_pressed, "the terms are not accepted in advance")
	check(account._validation_error() == LocalizationManager.get_text("error_terms_required"), "no registration without accepting the terms")
	var account_scroll: ScrollContainer = lobby._sheet_holder.get_parent()
	var filler := Control.new()  # Longer than the sheet, as on a real screen
	filler.custom_minimum_size.y = 2000
	account.credential_form.add_child(filler)
	await tree.process_frame
	await tree.process_frame
	account_scroll.scroll_vertical = 1000
	check(account_scroll.scroll_vertical > 0, "the registration form is scrolled down")
	account._on_credential_form_confirm_pressed()  # Refused without calling the API
	check(account.login_status_label.text == LocalizationManager.get_text("error_terms_required") and account_scroll.scroll_vertical == 0,
		"the refusal is shown and in view")
	filler.free()
	account.terms_check.button_pressed = true
	check(account._validation_error() == "", "matching passwords and accepted terms: valid")
	account._show_form(true)
	check(not account.confirm_password_line_edit.visible and not account.terms_box.visible, "login has no confirm password and no terms")
	account._show_form(false)
	check(not account.terms_check.button_pressed, "the terms are asked again every time")
	account._show_delete_confirm()
	check(account.delete_confirm.visible and not account.delete_account_button.visible and account.delete_password_line_edit.text == "",
		"delete account asks for confirmation first")
	account._on_delete_confirm_pressed()  # Empty password: refused without calling the API
	check(account.login_status_label.text == LocalizationManager.get_text("account_empty_fields"), "deleting needs the password")
	lobby.close_sheet()

	lobby.free()

	# Back from a level whose menu was open (Back to menu, end of match): the lobby's skater takes input
	var panel: OptionPanel = load("res://scene/panels/optionPanel/OptionPanel.tscn").instantiate()
	tree.root.add_child(panel)
	panel.display_option_panel()
	check(GlobalVariables.is_option_panel_open, "in-game menu open")
	panel.free()
	check(not GlobalVariables.is_option_panel_open, "leaving the level clears the menu flag")
	lobby = load(GlobalVariables.start_menu_path).instantiate()
	lobby.preview_status = 2
	tree.root.add_child(lobby)
	await tree.process_frame
	check(lobby._skater.should_process_input(), "lobby skater takes input after a match")
	lobby.free()
	return failures


func touch(position: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = position
	event.pressed = pressed
	return event


func move(skater: LobbySkater, direction: int) -> void:
	"""Same path as a key press, then wait until the skater (and any conveyor push) has stopped"""
	skater.set_movement_direction(direction)
	skater.process_movement_request()
	for frame in 600:
		await tree.physics_frame
		if skater.action_state == PlayerBase.ActionState.IDLE and frame > 5:
			break
	await tree.physics_frame


func check(condition: bool, what: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", what)
