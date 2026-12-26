class_name FriendsMenu
extends VBoxContainer
# Lobby sheet "Play with a friend": pick a difficulty and create a room (its code and difficulty are shown, with the
# player's character waiting on the ice next to a silhouette),
# or type the friend's code and join (the room's difficulty is shown while joining and in the match HUD).
# The first time a notice comes before all this: what Epic receives, and the EULA to accept. Nothing reaches Epic
# before that, because only host_room / join_room start EOS and their buttons are not there yet.
# Pure view over FriendsSession. Progress and errors go to the lobby's status label (status_label),
# the same one ClientManager writes to.

const COPIED_SECONDS := 2.0

var theme_name := ArtPalette.current_theme()  # The lobby sets its own
var status_label: Label
var epic_notice := VBoxContainer.new()
var accept_button := Button.new()
var _notice_texts := {}  # Label or button -> localization key
var _terms_accepted := false
var intro := Label.new()
var difficulty_label := Label.new()
var difficulty_row := HBoxContainer.new()
var _copied: Tween  # Puts the text of copy_button back
var _difficulty_buttons: Array[Button] = []
var selected_difficulty := ""  # FriendsSession.DIFFICULTIES; "" = progressive
var create_button := Button.new()
var or_label := Label.new()
var code_edit := LineEdit.new()
var join_button := Button.new()
var join_row := HBoxContainer.new()
var code_label := Label.new()  # Room code while hosting
var copy_button := Button.new()
var stage := IceStage.new(290, 96)
var share_label := Label.new()
var room_difficulty_label := Label.new()  # While hosting

func _ready() -> void:
	_build_epic_notice()
	for label in [intro, or_label, share_label, difficulty_label]:
		label.theme_type_variation = "MutedLabel"
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	or_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	share_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_difficulty_label.theme_type_variation = "AccentLabel"
	room_difficulty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	difficulty_row.add_theme_constant_override("separation", 6)
	var group := ButtonGroup.new()
	for value in FriendsSession.DIFFICULTIES:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.theme_type_variation = "SegmentButton"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.set_pressed_no_signal(value == selected_difficulty)
		button.toggled.connect(func(on: bool):
			if on:
				selected_difficulty = value
				AudioManager.play_ui_sound("select"))
		button.set_meta("difficulty", value)
		difficulty_row.add_child(button)
		_difficulty_buttons.append(button)
	code_label.theme_type_variation = "CodeLabel"
	code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	copy_button.theme_type_variation = "ChipButton"
	copy_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	copy_button.pressed.connect(_on_copy_pressed)
	stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stage.theme_name = theme_name
	create_button.theme_type_variation = "PrimaryButton"
	code_edit.max_length = 12  # Room codes are 6 characters; room for spaces/dashes typed by the user
	code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT
	join_row.add_child(code_edit)
	join_row.add_child(join_button)
	for control in [intro, difficulty_label, difficulty_row, create_button, or_label, join_row, code_label, copy_button, stage, room_difficulty_label, share_label]:
		add_child(control)
	create_button.pressed.connect(_on_create_pressed)
	join_button.pressed.connect(_on_join_pressed)
	code_edit.text_submitted.connect(func(_text): _on_join_pressed())
	FriendsSession.state_changed.connect(_on_state_changed)
	FriendsSession.failed.connect(_on_failed)
	LocalizationManager.language_changed.connect(func(_language): update_texts())
	update_texts()
	_on_state_changed(FriendsSession.state)

func _build_epic_notice() -> void:
	epic_notice.add_theme_constant_override("separation", 8)
	add_child(epic_notice)
	for key in ["friends_epic_service", "friends_epic_data", "friends_epic_friend", "friends_epic_terms"]:
		var label := Label.new()
		label.theme_type_variation = "MutedLabel"
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_notice_texts[label] = key
		epic_notice.add_child(label)
	var documents := HFlowContainer.new()
	documents.add_theme_constant_override("h_separation", 24)
	for document in ["eula", "privacy"]:
		var link := LinkButton.new()
		link.focus_mode = Control.FOCUS_ALL
		link.pressed.connect(GameAPI.open_legal_page.bind(document))
		_notice_texts[link] = "legal_" + document
		documents.add_child(link)
	epic_notice.add_child(documents)
	accept_button.theme_type_variation = "PrimaryButton"
	accept_button.pressed.connect(_on_accept_pressed)
	_notice_texts[accept_button] = "friends_epic_accept"
	epic_notice.add_child(accept_button)

func update_texts() -> void:
	for control in _notice_texts:
		control.text = LocalizationManager.get_text(_notice_texts[control])
	intro.text = LocalizationManager.get_text("friends_intro")
	create_button.text = LocalizationManager.get_text("friends_create_room")
	or_label.text = LocalizationManager.get_text("lobby_or")
	copy_button.text = LocalizationManager.get_text("friends_copy_code")
	join_button.text = LocalizationManager.get_text("friends_join_room")
	code_edit.placeholder_text = LocalizationManager.get_text("friends_code_placeholder")
	share_label.text = LocalizationManager.get_text("friends_share_code")
	difficulty_label.text = LocalizationManager.get_text("friends_difficulty")
	for button in _difficulty_buttons:
		button.text = LocalizationManager.get_text(FriendsSession.difficulty_label_key(button.get_meta("difficulty")))
	room_difficulty_label.text = LocalizationManager.get_text("friends_room_difficulty",
		[LocalizationManager.get_text(FriendsSession.difficulty_label_key(FriendsSession.difficulty))])

func open() -> void:
	code_edit.text = ""
	_terms_accepted = LegalTerms.are_accepted()
	if is_node_ready():
		_on_state_changed(FriendsSession.state)

func close() -> void:
	"""The sheet was closed: stop hosting / leave the room"""
	FriendsSession.leave()

func _on_accept_pressed() -> void:
	AudioManager.play_ui_sound("click")
	LegalTerms.accept()
	_terms_accepted = true
	_on_state_changed(FriendsSession.state)
	if KeyNavigation.active:
		KeyNavigation.focus_first.call_deferred(self)  # The button that had the focus is gone

func _on_create_pressed() -> void:
	AudioManager.play_ui_sound("click")
	FriendsSession.host_room(selected_difficulty)

func _on_copy_pressed() -> void:
	"""The button itself says that it worked, for a moment"""
	AudioManager.play_ui_sound("select")
	DisplayServer.clipboard_set(FriendsSession.room_code)
	copy_button.text = LocalizationManager.get_text("friends_code_copied")
	copy_button.icon = LobbyStyle.tick_icon(LobbyStyle.ONLINE)
	if _copied:
		_copied.kill()
	_copied = create_tween()
	_copied.tween_callback(func():
		copy_button.icon = null
		copy_button.text = LocalizationManager.get_text("friends_copy_code")).set_delay(COPIED_SECONDS)

func _on_join_pressed() -> void:
	AudioManager.play_ui_sound("click")
	FriendsSession.join_room(code_edit.text)

func _on_state_changed(state: FriendsSession.State) -> void:
	var idle = state == FriendsSession.State.IDLE
	var hosting = state == FriendsSession.State.HOSTING
	epic_notice.visible = idle and not _terms_accepted
	for control in [intro, difficulty_label, difficulty_row, create_button, or_label, join_row]:
		control.visible = idle and _terms_accepted
	for control in [code_label, copy_button, stage, room_difficulty_label, share_label]:
		control.visible = hosting
	add_theme_constant_override("separation", 8 if hosting else 12)  # Everything shows with the largest text too
	code_label.text = FriendsSession.room_code
	update_texts()  # The room's difficulty
	match state:
		FriendsSession.State.STARTING:
			_show_status(LocalizationManager.get_text("friends_starting"))
		FriendsSession.State.CREATING:
			_show_status(LocalizationManager.get_text("friends_creating_room"))
		FriendsSession.State.HOSTING:
			stage.show_characters([PlayerSkins.selected(), ""])
			if status_label:
				status_label.hide()  # ClientManager's message repeats the sheet and would cover it
			if KeyNavigation.active:
				copy_button.grab_focus.call_deferred()  # The button that had the focus is gone
		# JOINING messages come from ClientManager (they know the room code)

func _on_failed(message: String) -> void:
	if is_inside_tree():
		AudioManager.play_ui_sound("error")
		_show_status(message)

func _show_status(message: String) -> void:
	if status_label:
		status_label.text = message
		status_label.show()
