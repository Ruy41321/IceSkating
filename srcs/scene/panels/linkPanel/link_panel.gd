class_name LinkPanel
extends CanvasLayer
# "Play with a friend": covers the match while the other player's connection is down (FriendsSession.link_lost).
# Shows how long the game keeps trying and lets the player leave. Built in code in the lobby's style.

const CARD_WIDTH := 560.0

var _info := Label.new()

func _ready() -> void:
	layer = 50  # Above the level's HUD and menus
	var colors := LobbyStyle.colors(ArtPalette.current_theme())
	var root := Control.new()  # Stops every touch and click
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = LobbyStyle.make_theme(colors)
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(colors.background, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = CARD_WIDTH
	card.add_theme_stylebox_override("panel", LobbyStyle.box(Color(colors.background, 0.95), 20, 28, 24, colors.border, 1))
	center.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	card.add_child(column)
	var title := Label.new()
	title.text = LocalizationManager.get_text("link_title")
	title.theme_type_variation = "HeadingLabel"
	for label in [title, _info]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(label)
	var leave := Button.new()
	leave.text = LocalizationManager.get_text("link_leave")
	leave.custom_minimum_size.y = 60
	leave.pressed.connect(func():
		AudioManager.play_ui_sound("click")
		ClientManager.handle_exit())
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		leave.set_focus_neighbor(side, ".")  # The keys never reach the menu below
	leave.focus_next = "."
	leave.focus_previous = "."
	column.add_child(leave)
	get_viewport().gui_release_focus()
	if KeyNavigation.active:
		leave.grab_focus()
	_process(0.0)

func _input(event: InputEvent) -> void:
	if KeyNavigation.start_focus(event, self):
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if FriendsSession.is_link_open:
		_info.text = LocalizationManager.get_text("link_restored")
	else:
		_info.text = LocalizationManager.get_text("link_waiting_friend" if ServerManager.is_friends_host() else "link_reconnecting",
			[ceili(FriendsSession.reconnect_seconds_left)])
