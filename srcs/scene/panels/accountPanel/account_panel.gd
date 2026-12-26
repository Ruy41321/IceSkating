class_name AccountPanel
extends VBoxContainer

# Lobby sheet "Account": the reasons to have one next to the player's character, login (username or email),
# registration (username + email + password typed twice + checkbox for age, EULA and privacy policy, confirmed by an
# emailed link), password reset and resend of the confirmation link; when logged in, a card with the character and the
# user's numbers, Logout and Delete account (a confirmation step that asks for the password again).
# Passwords are sent as typed, over HTTPS, and hashed by the server (Argon2id).

const USERNAME_PATTERN = "^[A-Za-z0-9_]{3,20}$"
const PASSWORD_MIN_LENGTH = 8

const FORM_FONT_SIZE = 20  # Smaller than the other sheets: the whole registration fits without scrolling

signal trying_to_play_without_login  # Emitted by others: the lobby opens this sheet with a hint
signal account_changed  # Logged in or out

var theme_name := ArtPalette.current_theme()  # The lobby sets its own
var refresh: Callable = ClientManager.update_user_data  # Screenshots replace it

var login_status_label := Label.new()
var account_menu := VBoxContainer.new()
var reasons := VBoxContainer.new()  # Why to sign up
var entry_stage := IceStage.new(170, 130)
var login_button := Button.new()
var register_button := Button.new()
var credential_form := VBoxContainer.new()
var username_line_edit := LineEdit.new()
var email_line_edit := LineEdit.new()
var password_line_edit := LineEdit.new()
var confirm_password_line_edit := LineEdit.new()  # Registration only
var terms_box := VBoxContainer.new()  # Registration only: checkbox and links to the two documents
var terms_check := CheckBox.new()
var eula_button := LinkButton.new()
var privacy_button := LinkButton.new()
var credential_form_confirm_button := Button.new()
var back_to_account_button := Button.new()
var forgot_password_button := LinkButton.new()
var resend_verification_button := LinkButton.new()
var player_stats := VBoxContainer.new()  # Skater card and tiles
var card_stage := IceStage.new(170, 130)
var username_label: Label
var stat_tiles := HBoxContainer.new()
var logout_button := Button.new()
var delete_account_button := LinkButton.new()
var delete_confirm := VBoxContainer.new()  # Warning, password, Cancel / Delete forever
var delete_warning := Label.new()
var delete_password_line_edit := LineEdit.new()
var delete_cancel_button := Button.new()
var delete_confirm_button := Button.new()

var wanna_login: bool = false  # true: login form, false: registration form
var _username_regex := RegEx.create_from_string(USERNAME_PATTERN)

func _init() -> void:
	login_status_label.theme_type_variation = "AccentLabel"
	login_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	login_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	login_button.theme_type_variation = "PrimaryButton"
	var welcome := HBoxContainer.new()
	welcome.add_theme_constant_override("separation", 16)
	welcome.add_child(entry_stage)
	reasons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reasons.alignment = BoxContainer.ALIGNMENT_CENTER
	welcome.add_child(reasons)
	account_menu.add_child(welcome)
	account_menu.add_child(login_button)
	account_menu.add_child(register_button)

	credential_form.add_theme_constant_override("separation", 8)
	email_line_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	password_line_edit.secret = true
	confirm_password_line_edit.secret = true
	for line_edit in [username_line_edit, email_line_edit, password_line_edit, confirm_password_line_edit]:
		line_edit.custom_minimum_size.y = 42
		line_edit.add_theme_font_size_override("font_size", Settings.font_size(FORM_FONT_SIZE))
		line_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		credential_form.add_child(line_edit)
	terms_box.add_theme_constant_override("separation", 5)
	terms_check.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	terms_box.add_child(terms_check)
	var documents := HFlowContainer.new()
	documents.alignment = FlowContainer.ALIGNMENT_CENTER
	documents.add_theme_constant_override("h_separation", 24)
	for link in [eula_button, privacy_button]:
		link.focus_mode = Control.FOCUS_ALL
		documents.add_child(link)
	terms_box.add_child(documents)
	credential_form.add_child(terms_box)
	var buttons := HBoxContainer.new()
	for button in [back_to_account_button, credential_form_confirm_button]:
		button.add_theme_font_size_override("font_size", Settings.font_size(22))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(button)
	credential_form_confirm_button.theme_type_variation = "PrimaryButton"
	credential_form.add_child(buttons)
	for link in [forgot_password_button, resend_verification_button]:
		link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		link.focus_mode = Control.FOCUS_ALL
		credential_form.add_child(link)

	player_stats.add_child(stat_tiles)
	delete_account_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	delete_account_button.focus_mode = Control.FOCUS_ALL
	delete_account_button.add_theme_color_override("font_color", Color(LobbyStyle.TEXT, 0.6))

	delete_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	delete_confirm.add_child(delete_warning)
	delete_password_line_edit.secret = true
	delete_password_line_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	delete_confirm.add_child(delete_password_line_edit)
	var delete_buttons := HBoxContainer.new()
	for button in [delete_cancel_button, delete_confirm_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		delete_buttons.add_child(button)
	delete_confirm_button.add_theme_color_override("font_color", LobbyStyle.OFFLINE)
	delete_confirm.add_child(delete_buttons)

	for control in [login_status_label, account_menu, credential_form, player_stats, logout_button, delete_account_button, delete_confirm]:
		add_child(control)
		control.hide()

func _ready():
	setup_signals()
	LocalizationManager.language_changed.connect(_on_language_changed)
	update_all_texts()

func _on_language_changed(_new_language: String) -> void:
	update_all_texts()
	if player_stats.visible and ClientManager.is_logged_in:
		update_player_stats_display()

func _build_skater_card() -> void:
	"""The character on the ice next to the username. At the first opening: the lobby has set the theme by then"""
	var colors := LobbyStyle.colors(theme_name)
	for stage in [entry_stage, card_stage]:
		stage.theme_name = theme_name
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", LobbyStyle.box(LobbyStyle.block_color(colors), 14, 16, 12, colors.accent, 2))
	player_stats.add_child(card)
	player_stats.move_child(card, 0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	card.add_child(row)
	row.add_child(card_stage)
	username_label = LobbyStyle.label("", 34, colors.text)
	username_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	LobbyStyle.fit(username_label, 34, 16)
	row.add_child(username_label)

func _fill_reasons() -> void:
	"""What an account is for, each with its icon"""
	var colors := LobbyStyle.colors(theme_name)
	for child in reasons.get_children():
		child.free()
	reasons.add_child(LobbyStyle.label(LocalizationManager.get_text("account_reasons"), 22, colors.accent))
	for reason in [["progress", LobbyStyle.tick_icon(colors.accent)], ["leaderboard", LobbyStyle.podium_icon(colors.accent)], ["career", LobbyStyle.trophy_icon(colors.accent)]]:
		var row := HBoxContainer.new()
		row.add_child(LobbyStyle.picture(reason[1], 24))
		var text := LobbyStyle.label(LocalizationManager.get_text("account_reason_" + reason[0]), 19, colors.text, LobbyStyle.WEIGHT_REGULAR)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		reasons.add_child(row)

func update_all_texts() -> void:
	_fill_reasons()
	login_button.text = LocalizationManager.get_text("account_login")
	register_button.text = LocalizationManager.get_text("account_register")
	logout_button.text = LocalizationManager.get_text("account_logout")
	credential_form_confirm_button.text = LocalizationManager.get_text("account_submit")
	back_to_account_button.text = LocalizationManager.get_text("account_back")
	forgot_password_button.text = LocalizationManager.get_text("account_forgot_password")
	resend_verification_button.text = LocalizationManager.get_text("account_resend_verification")
	username_line_edit.placeholder_text = LocalizationManager.get_text("account_login_identifier" if wanna_login else "account_username")
	email_line_edit.placeholder_text = LocalizationManager.get_text("account_email")
	password_line_edit.placeholder_text = LocalizationManager.get_text("account_password")
	confirm_password_line_edit.placeholder_text = LocalizationManager.get_text("account_confirm_password")
	terms_check.text = LocalizationManager.get_text("account_terms")
	eula_button.text = LocalizationManager.get_text("legal_eula")
	privacy_button.text = LocalizationManager.get_text("legal_privacy")
	delete_account_button.text = LocalizationManager.get_text("account_delete")
	delete_warning.text = LocalizationManager.get_text("account_delete_warning")
	delete_password_line_edit.placeholder_text = LocalizationManager.get_text("account_password")
	delete_cancel_button.text = LocalizationManager.get_text("account_back")
	delete_confirm_button.text = LocalizationManager.get_text("account_delete_confirm")

func setup_signals() -> void:
	login_button.pressed.connect(_show_form.bind(true))
	register_button.pressed.connect(_show_form.bind(false))
	credential_form_confirm_button.pressed.connect(_on_credential_form_confirm_pressed)
	password_line_edit.text_submitted.connect(func(_text): _on_credential_form_confirm_pressed())
	confirm_password_line_edit.text_submitted.connect(func(_text): _on_credential_form_confirm_pressed())
	eula_button.pressed.connect(GameAPI.open_legal_page.bind("eula"))
	privacy_button.pressed.connect(GameAPI.open_legal_page.bind("privacy"))
	back_to_account_button.pressed.connect(open)
	forgot_password_button.pressed.connect(_on_forgot_password_pressed)
	resend_verification_button.pressed.connect(_on_resend_verification_pressed)
	logout_button.pressed.connect(_on_logout_button_pressed)
	delete_account_button.pressed.connect(_show_delete_confirm)
	delete_cancel_button.pressed.connect(show_player_stats)
	delete_confirm_button.pressed.connect(_on_delete_confirm_pressed)
	delete_password_line_edit.text_submitted.connect(func(_text): _on_delete_confirm_pressed())

	GameAPI.login_completed.connect(_on_login_completed)
	GameAPI.login_failed.connect(_show_error)

func _on_logout_button_pressed() -> void:
	AudioManager.play_ui_sound("click")
	GameAPI.logout()  # Also clears ClientManager.is_logged_in / user_data
	account_changed.emit()
	open()

func _show_delete_confirm() -> void:
	"""Second step of Delete account: nothing is deleted until the password is typed and confirmed"""
	AudioManager.play_ui_sound("click")
	player_stats.hide()
	logout_button.hide()
	delete_account_button.hide()
	login_status_label.hide()
	delete_password_line_edit.text = ""
	delete_confirm_button.disabled = false
	delete_confirm.show()

func _on_delete_confirm_pressed() -> void:
	if delete_confirm_button.disabled:
		return
	AudioManager.play_ui_sound("click")
	if delete_password_line_edit.text.is_empty():
		_show_error(LocalizationManager.get_text("account_empty_fields"))
		return
	delete_confirm_button.disabled = true
	_show_status(LocalizationManager.get_text("account_connecting"))
	var result = await GameAPI.delete_account(delete_password_line_edit.text)
	delete_password_line_edit.text = ""
	delete_confirm_button.disabled = false
	if not result.success:
		_show_error(result.error)
		return
	account_changed.emit()  # GameAPI already logged out locally
	open()
	_show_status(LocalizationManager.get_text("account_deleted"))

func open() -> void:
	"""Reset the sheet: the stats when logged in (also through auto-login), Login / Register otherwise"""
	if not username_label:
		_build_skater_card()
	login_status_label.hide()
	credential_form.hide()
	delete_confirm.hide()
	if not ClientManager.is_logged_in:
		player_stats.hide()
		logout_button.hide()
		delete_account_button.hide()
		account_menu.show()
		entry_stage.show_characters([PlayerSkins.selected()])
		_clear_fields()
	else:
		show_player_stats()

func show_login_required() -> void:
	_show_status(LocalizationManager.get_text("account_login_required"))

func _show_form(login: bool) -> void:
	AudioManager.play_ui_sound("click")
	wanna_login = login
	account_menu.hide()
	login_status_label.hide()
	credential_form.show()
	email_line_edit.visible = not login
	confirm_password_line_edit.visible = not login
	terms_box.visible = not login
	forgot_password_button.visible = login
	resend_verification_button.hide()
	_clear_fields()
	update_all_texts()
	_set_busy(false)

func _clear_fields() -> void:
	username_line_edit.text = ""
	email_line_edit.text = ""
	password_line_edit.text = ""
	confirm_password_line_edit.text = ""
	terms_check.button_pressed = false  # Never ticked in advance

func _set_busy(busy: bool) -> void:
	credential_form_confirm_button.disabled = busy
	forgot_password_button.disabled = busy
	resend_verification_button.disabled = busy

func _show_error(message: String) -> void:
	AudioManager.play_ui_sound("error")
	_show_status(message)

func _show_status(message: String) -> void:
	login_status_label.text = message
	login_status_label.show()
	# The registration form is longer than the sheet: whoever pressed Confirm at its end must see the answer
	var scroll := get_parent().get_parent() as ScrollContainer if is_inside_tree() else null
	if scroll:
		scroll.scroll_vertical = 0

func _validation_error() -> String:
	"""Client-side check of the form (the server validates again): an error message, empty if valid"""
	var username = username_line_edit.text.strip_edges()
	if username.is_empty() or password_line_edit.text.is_empty() or (not wanna_login and email_line_edit.text.strip_edges().is_empty()):
		return LocalizationManager.get_text("account_empty_fields")
	if wanna_login:
		return ""
	if _username_regex.search(username) == null:
		return LocalizationManager.get_error_message("INVALID_USERNAME")
	if not "@" in email_line_edit.text or not "." in email_line_edit.text.get_slice("@", 1):
		return LocalizationManager.get_error_message("INVALID_EMAIL")
	if password_line_edit.text.length() < PASSWORD_MIN_LENGTH:
		return LocalizationManager.get_error_message("INVALID_PASSWORD")
	if confirm_password_line_edit.text != password_line_edit.text:
		return LocalizationManager.get_text("account_password_mismatch")
	if not terms_check.button_pressed:
		return LocalizationManager.get_error_message("TERMS_REQUIRED")
	return ""

func _on_credential_form_confirm_pressed() -> void:
	if credential_form_confirm_button.disabled:
		return
	AudioManager.play_ui_sound("click")
	var error = _validation_error()
	if not error.is_empty():
		_show_error(error)
		return
	_set_busy(true)
	resend_verification_button.hide()
	_show_status(LocalizationManager.get_text("account_connecting"))
	var login = username_line_edit.text.strip_edges()
	if wanna_login:
		var result = await GameAPI.login_user(login, password_line_edit.text)
		if not result.success:
			_show_error(result.error)
			resend_verification_button.visible = result.code == "email_not_verified"
		# success is handled by _on_login_completed (also used by auto-login)
	else:
		var email = email_line_edit.text.strip_edges()
		var result = await GameAPI.register_user(login, email, password_line_edit.text, terms_check.button_pressed)
		if result.success:
			# No session yet: switch to the login form, the user logs in after confirming the email.
			_show_form(true)
			username_line_edit.text = login
			if result.verification_email_sent:
				_show_status(LocalizationManager.get_text("account_register_done") % email)
			else:
				_show_error(LocalizationManager.get_text("account_register_mail_failed"))
				resend_verification_button.show()
		else:
			_show_error(result.error)
	_set_busy(false)

func _on_forgot_password_pressed() -> void:
	var login = username_line_edit.text.strip_edges()
	if login.is_empty():
		_show_error(LocalizationManager.get_text("account_enter_login_first"))
		return
	_set_busy(true)
	var result = await GameAPI.request_password_reset(login)
	_show_status(LocalizationManager.get_text("account_reset_sent") if result.success else result.error)
	_set_busy(false)

func _on_resend_verification_pressed() -> void:
	var login = username_line_edit.text.strip_edges()
	if login.is_empty():
		_show_error(LocalizationManager.get_text("account_enter_login_first"))
		return
	_set_busy(true)
	var result = await GameAPI.resend_verification_email(login)
	_show_status(LocalizationManager.get_text("account_verification_sent") if result.success else result.error)
	_set_busy(false)

func _on_login_completed(success: bool, user_data: Dictionary, is_auto_login: bool) -> void:
	if not success:
		return  # GameAPI already stored the session in ClientManager
	login_status_label.hide()
	_set_busy(false)
	account_changed.emit()
	# Manual login: show the stats; auto-login: only prepare, the sheet stays closed
	if not is_auto_login:
		show_player_stats()
	else:
		GlobalVariables.d_info("Auto-login completed, interface ready", "AUTHENTICATION")

func show_player_stats() -> void:
	player_stats.show()
	account_menu.hide()
	credential_form.hide()
	delete_confirm.hide()
	login_status_label.hide()
	logout_button.show()
	delete_account_button.show()
	card_stage.show_characters([PlayerSkins.selected()])
	update_player_stats_display()
	await refresh.call()  # Fresh numbers from the server
	if player_stats.visible and ClientManager.is_logged_in:
		update_player_stats_display()
	elif player_stats.visible:  # The session was revoked meanwhile: not a card without data
		open()
		_show_status(LocalizationManager.get_text("account_session_expired"))
	account_changed.emit()

func update_player_stats_display() -> void:
	var colors := LobbyStyle.colors(theme_name)
	var data := ClientManager.user_data
	username_label.text = str(data.get("username", ""))
	for child in stat_tiles.get_children():
		child.free()
	var rank = data.get("rank")  # null without a Ranked score
	for stat in [
		["stats_levels_completed", str(data.get("mapsCompleted", 0)), colors.text],
		["stats_best_score", str(data.get("bestScore", 0)), colors.accent],
		["stats_rank", LocalizationManager.get_text("leaderboard_rank", [rank]) if rank else "–", colors.text],
	]:
		stat_tiles.add_child(LobbyStyle.stat_tile(colors, stat[1], LocalizationManager.get_text(stat[0]), 40, stat[2]))
