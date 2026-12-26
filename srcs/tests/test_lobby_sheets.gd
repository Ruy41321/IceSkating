extends RefCounted
# Lobby sheets with the characters: account (entry, registration that fits, skater card, revoked session), character
# choice, Quick play cards, Epic notice, waiting for a friend, going back to the menu; texts and focus. Run through tests/run_tests.gd.

const SCREEN := Vector2i(1152, 648)
const FILE := "user://test_lobby_sheets.cfg"

var failures := 0
var tree: SceneTree
var lobby: Control
var scroll: ScrollContainer


func run() -> int:
	tree = Engine.get_main_loop()
	var saved := [ClientManager.is_logged_in, ClientManager.user_data, LocalizationManager.current_language, Settings._values.text_size, tree.root.size, PlayerSkins.selected(), Settings.path]
	DirAccess.remove_absolute(FILE)
	Settings.path = FILE  # Nobody accepted the EULA yet
	tree.root.size = SCREEN
	LocalizationManager.current_language = "en"
	await _open_lobby()
	await _test_account()
	await _test_skin()
	await _test_quick()
	await _test_epic_notice()
	await _test_friends()
	await _test_opener()
	lobby.free()
	for text_size in [1, 2]:
		Settings._values.text_size = text_size
		await _open_lobby()
		await _test_layout(text_size)
		lobby.free()
	ClientManager.is_logged_in = saved[0]
	ClientManager.user_data = saved[1]
	LocalizationManager.current_language = saved[2]
	Settings._values.text_size = saved[3]
	tree.root.size = saved[4]
	PlayerSkins.select(saved[5])
	Settings.path = saved[6]
	DirAccess.remove_absolute(FILE)
	KeyNavigation.active = false
	return failures


func _test_account() -> void:
	var account: AccountPanel = lobby.account_panel
	_log_in({})
	await _open("account")
	check(_texts(account.reasons).size() == 4 and account.reasons.is_visible_in_tree(), "logged out: the reasons to sign up")
	check(_focus_of_first_key() == account.login_button, "the focus starts on Log in")
	lobby.close_sheet()

	_log_in({"username": "luigi", "mapsCompleted": 34, "bestScore": 12, "rank": 3})
	account.refresh = func(): ClientManager.user_data.bestScore = 13
	await _open("account")
	check(account.username_label.text == "luigi", "the skater card has the name")
	check(_texts(account.stat_tiles) == ["34", "Levels completed", "13", "Best streak", "#3", "Rank"], "and fresh numbers: %s" % [_texts(account.stat_tiles)])
	check(_focus_of_first_key() == account.logout_button, "the focus starts on Log out")
	account.delete_account_button.pressed.emit()
	check(account.delete_confirm.visible and not account.player_stats.visible, "Delete account still asks for the password")
	account.delete_cancel_button.pressed.emit()
	check(account.player_stats.visible, "Back returns to the card")
	lobby.close_sheet()

	_log_in({"username": "new", "mapsCompleted": 0, "bestScore": 0, "rank": null})
	account.refresh = func(): pass
	await _open("account")
	check(_texts(account.stat_tiles)[4] == "–", "no rank yet")
	lobby.close_sheet()

	account.refresh = func(): _log_in({})  # What update_user_data does when the server refuses the session
	await _open("account")
	check(account.account_menu.visible and not account.player_stats.visible, "a revoked session goes back to Log in, not to an empty card")
	check(account.login_status_label.visible and account.login_status_label.text == LocalizationManager.get_text("account_session_expired"), "and says why")
	account.refresh = func(): pass
	lobby.close_sheet()


func _test_skin() -> void:
	await _open("skin")
	var menu: SkinMenu = lobby.skin_menu
	menu._buttons["yeti"].pressed.emit()
	var shown: AtlasTexture = menu._stage._figures[0].texture
	check(menu._stage._figures.size() == 1 and shown.atlas == PlayerSkins.texture("yeti"), "the picked character is the large one")
	check(menu._buttons["yeti"].theme_type_variation == "PrimaryButton" and menu._buttons["kid"].theme_type_variation == "", "and the lit thumbnail")
	var frames := {}
	for i in 40:
		menu._stage._process(0.09)
		frames[shown.region.position.x] = true
	check(frames.size() > 2, "it moves: %d frames" % frames.size())
	check(_focus_of_first_key() == menu._buttons[PlayerSkins.SKINS[0]], "the focus starts on the first character")
	lobby.close_sheet()


func _test_quick() -> void:
	await _open("quick")
	var cards: Array = lobby.difficulty_menu.find_children("*", "Button", true, false)
	check(cards.map(func(card): return str(card.name)) == ["easy", "medium", "hard"], "three cards")
	check(_texts(cards[2]) == ["Hard", "Large map", "From 31 moves"], "with their numbers: %s" % [_texts(cards[2])])
	check(_focus_of_first_key() == cards[0] and cards[0].find_valid_focus_neighbor(SIDE_RIGHT) == cards[1], "the focus starts on Easy and moves right")
	for difficulty in MiniMap.EXAMPLES:
		var grid: Array = MiniMap.EXAMPLES[difficulty]
		check(grid.all(func(row): return row.length() == grid.size()) and "".join(grid).count("I") == 1 and "".join(grid).count("E") == 1, "%s: a square map with an entrance and an exit" % difficulty)
		var level: int = lobby.DIFFICULTIES[difficulty].level
		check(int(LevelManager.difficulty_for_type(difficulty)) in [level, level + 1], "%s: the numbers are of its maps" % difficulty)
	lobby.close_sheet()


func _test_epic_notice() -> void:
	var menu: FriendsMenu = lobby.friends_menu
	var other := ConfigFile.new()
	other.set_value("localization", "language", "de")
	other.save(FILE)
	await _open("friends")
	check(menu.epic_notice.is_visible_in_tree() and not menu.create_button.visible and not menu.join_row.visible, "the first time: the notice, no way to create or join")
	check(FriendsSession._eos == null and FriendsSession.state == FriendsSession.State.IDLE, "EOS is not started")
	lobby.close_sheet()
	check(not LegalTerms.are_accepted(), "Back accepts nothing")
	await _open("friends")
	check(menu.epic_notice.visible, "so the notice comes back")
	KeyNavigation.active = true
	menu.accept_button.grab_focus()
	menu.accept_button.pressed.emit()
	await tree.process_frame
	check(not menu.epic_notice.visible and menu.create_button.visible and menu.join_row.visible, "accepted: create or join")
	check(menu.is_ancestor_of(tree.root.gui_get_focus_owner()), "with keys, the focus stays in the sheet")
	KeyNavigation.active = false
	check(FriendsSession._eos == null, "EOS still waits for Create or Join")
	lobby.close_sheet()
	var saved := ConfigFile.new()
	saved.load(FILE)
	check(saved.get_value("legal", "accepted_version") == LegalTerms.VERSION and saved.get_value("legal", "accepted_at").ends_with("Z"), "version and time are saved")
	check(saved.get_value("localization", "language") == "de", "the other settings are kept")
	await _open("friends")
	check(not menu.epic_notice.visible and menu.create_button.visible, "not asked twice")
	lobby.close_sheet()
	saved.set_value("legal", "accepted_version", "1.1")
	saved.save(FILE)
	await _open("friends")
	check(menu.epic_notice.visible and not menu.create_button.visible, "asked again when the version changes")
	lobby.close_sheet()
	LegalTerms.accept()


func _test_friends() -> void:
	await _open("friends")
	var menu: FriendsMenu = lobby.friends_menu
	KeyNavigation.active = true
	_host()
	await tree.process_frame
	check(menu.stage.is_visible_in_tree() and menu.stage._figures.size() == 2, "waiting: the player and a silhouette")
	check(not menu.create_button.visible and menu.code_label.text == "K7QF2M", "and the code")
	check(tree.root.gui_get_focus_owner() == menu.copy_button, "with keys, the focus goes to Copy")
	check(not lobby._toast.visible, "no message over the sheet")
	menu.copy_button.pressed.emit()
	check(menu.copy_button.text == "Copied!" and menu.copy_button.icon != null, "Copy says that it worked")
	await tree.create_timer(FriendsMenu.COPIED_SECONDS + 0.2).timeout
	check(menu.copy_button.text == "Copy the code" and menu.copy_button.icon == null, "for a moment")
	menu._on_state_changed(FriendsSession.State.IDLE)
	check(not menu.stage.visible and not menu.copy_button.visible and menu.create_button.visible, "back to the start")
	FriendsSession.room_code = ""
	KeyNavigation.active = false
	lobby.close_sheet()


func _test_opener() -> void:
	"""A sheet opened from inside another one, with the focus on a slider: Back still returns to the menu button"""
	var opener: Button = lobby._slabs["quick"]
	lobby.enter_menu(opener)
	await _open("options")
	await tree.process_frame
	var slider: Control = lobby.settings_panel.find_children("*", "HSlider", true, false)[0]
	slider.grab_focus()
	check(tree.root.gui_get_focus_owner() == slider, "the focus is on a slider")
	var errors := ErrorCounter.new()
	OS.add_logger(errors)
	await _open("info")
	OS.remove_logger(errors)
	check(errors.count == 0, "opening a sheet from a slider logs no errors: %d" % errors.count)
	await tree.process_frame
	lobby.close_sheet()
	check(tree.root.gui_get_focus_owner() == opener, "the focus goes back to the button that opened the first sheet")
	lobby.leave_menu()


func _test_layout(text_size: int) -> void:
	"""Every language: nothing wider than the sheet, one-line texts whole, and no scrolling (registration and Epic
	notice: only with the largest text)"""
	var account: AccountPanel = lobby.account_panel
	account.refresh = func(): pass
	for language in LocalizationManager.LANGUAGES:
		LocalizationManager.current_language = language
		LocalizationManager.language_changed.emit(language)
		for sheet in ["account", "register", "stats", "skin", "quick", "friends", "notice"]:
			_log_in({"username": "luigi", "mapsCompleted": 1234, "bestScore": 88, "rank": 1234} if sheet == "stats" else {})
			await _open({"register": "account", "stats": "account", "notice": "friends"}.get(sheet, sheet))
			if sheet == "register":
				account._show_form(false)
			elif sheet == "friends":
				_host()
			elif sheet == "notice":
				lobby.friends_menu._terms_accepted = false
				lobby.friends_menu._on_state_changed(FriendsSession.State.IDLE)
			await tree.process_frame
			await tree.process_frame
			var where := "%s, %s, text size %d" % [sheet, language, text_size]
			var content: Control = lobby._sheet_holder.get_child(0)
			check(content.size.x <= scroll.size.x - 10 + 1, "%s: as wide as the sheet: %s" % [where, content.size.x])
			var bar := scroll.get_v_scroll_bar()
			if not sheet in ["register", "notice"] or text_size == 1:
				check(bar.max_value <= bar.page, "%s: fits: %s in %s" % [where, bar.max_value, bar.page])
			else:
				scroll.scroll_vertical = 10000
				await tree.process_frame
				await tree.process_frame
				var last: Button = account.credential_form_confirm_button if sheet == "register" else lobby.friends_menu.accept_button
				check(scroll.get_global_rect().grow(1).encloses(last.get_global_rect()), "%s: scrolls to %s" % [where, last.text])
			for label in content.find_children("*", "Label", true, false):
				if label.is_visible_in_tree():
					var width: float = label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
					check(label.autowrap_mode != TextServer.AUTOWRAP_OFF or width <= label.size.x + 1, "%s: cut: %s" % [where, label.text])
			if sheet == "friends":
				lobby.friends_menu._on_state_changed(FriendsSession.State.IDLE)
				FriendsSession.room_code = ""
			lobby.close_sheet()


#region HELPERS

class ErrorCounter extends Logger:
	"""Counts the engine and script errors, which do not fail a test by themselves"""
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			count += 1


func _open_lobby() -> void:
	lobby = load(GlobalVariables.start_menu_path).instantiate()
	lobby.preview_status = 1  # ONLINE, no network
	lobby.show_friends = true
	tree.root.add_child(lobby)
	scroll = lobby._sheet_holder.get_parent()
	await tree.process_frame


func _open(sheet: String) -> void:
	lobby.open_sheet(sheet)
	await tree.process_frame


func _host() -> void:
	FriendsSession.room_code = "K7QF2M"
	lobby._toast.show()
	lobby.friends_menu._on_state_changed(FriendsSession.State.HOSTING)


func _log_in(user: Dictionary) -> void:
	ClientManager.is_logged_in = not user.is_empty()
	ClientManager.user_data = user


func _focus_of_first_key() -> Control:
	KeyNavigation.focus_first(lobby._sheet_holder)
	var focused := tree.root.gui_get_focus_owner()
	tree.root.gui_release_focus()
	return focused


func _texts(root: Node) -> Array:
	return root.find_children("*", "Label", true, false).map(func(label): return label.text)


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)

#endregion
