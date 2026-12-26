extends Control
## Lobby (main scene). Behind it a small ice rink drawn by the level renderer (LevelTileMap) where the
## player can already skate (the real PlayerBase rules) while a hint card explains each mechanic the first
## time it happens: a mini tutorial. On the left the main menu: Quick play (offline Training), Play with a friend (EOS P2P,
## FriendsSession) and Online (dedicated server: Career, Ranked). Top right: backend status, character,
## leaderboards, language, account. Every sub-menu opens in a frosted-glass panel that slides in from the right.
## When the backend does not answer, the lobby points to the two modes that still work.
## Keyboard and gamepad: the directions move the skater; Enter, Tab or A move the focus to the menu, Esc or B back to
## the rink. With a gamepad connected the lobby starts on the menu.

enum ServerStatus { CHECKING, ONLINE, OFFLINE, LOCAL }

const STATUS_REFRESH_SECONDS := 30.0
const TILE := 32
const MODE_ICONS := {
	"quick": preload("res://assets/ui/mode_quick.svg"),
	"friends": preload("res://assets/ui/mode_friends.svg"),
	"online": preload("res://assets/ui/mode_online.svg"),
}
const LOGO := preload("res://assets/logo/windows/logo_nobg.png")
const DIFFICULTIES := {  # Quick play. level: the easiest maps of LevelManager.difficulty_for_type()
	"easy": {"level": 1, "color": LobbyStyle.ONLINE},
	"medium": {"level": 3, "color": Color("ffc94d")},
	"hard": {"level": 5, "color": LobbyStyle.OFFLINE},
}
const MARGIN := 32.0
const MENU_WIDTH := 460.0
const PANEL_WIDTH := 540.0
const SLIDE_SECONDS := 0.28
# Tutorial rink (same characters as the .map format). Columns 0-12 are scenery under the menu; the
# playable area is columns 14-22, rows 2-9, walled in. From the entrance: right (slide), up (snow),
# left (conveyor up), right (exit); or up then right over the fragile ice into the hole.
const RINK := [
	"MMMMMMMMMMMMMMMMMMMMMMMM",
	"MGGGGGGGGGGGGMMMMMMMMMMM",
	"MGGGTTGGGGGGGMGGGGGGGEGM",
	"MGGGTTGGGGMGGMGGMGGGGGGM",
	"MGGGGGGGGGMGGMGGGGGGGGGM",
	"MGGGGGG2222GGMGGGG4GGGTM",
	"MGGGGGGGGGGGGMGGGGGGGGGM",
	"MGGDDGGGGGGGGMTGDDGGBGGM",
	"MGGGGGGGGGBGGMIGGGGGGGGM",
	"MGGGGGGGGGGGGMGGGGGGGGGM",
	"MMMMMMMMMMMMMMMMMMMMMMMM",
	"MMMMMMMMMMMMMMMMMMMMMMMM",
]
const RINK_SCALE := 2.0
const TEXT_SHEETS := ["info", "credits", "licenses"]  # Up and down scroll them
const TEXT_SCROLL_SPEED := 700.0  # Pixels per second
const SETTINGS_PATH := "user://settings.cfg"

static var reopen_sheet := ""  # Sheet to open again after the lobby rebuilt itself (a look setting changed)
static var _reopen_focus := ""  # Name of the control that had the focus then
static var _first_show := true  # Right after the boot splash: fade in from its colour

## Set before the node enters the tree to force a look (screenshot tool, tests)
var theme_name := ArtPalette.current_theme()
var preview_status := -1  # >= 0: show this ServerStatus and never call the network
var show_friends := FriendsSession.is_available()  # "Play with a friend" exists on this build/platform
var tutorial_done := _load_tutorial_done()  # Reached the exit once: no more hints

var server_status := ServerStatus.CHECKING
var colors: Dictionary

var _texts: Array = []  # [node, property, localization key, parameters (optional)], refreshed when the language changes
var _world := Node2D.new()  # The rink
var _tilemap: LevelTileMap
var _skater: LobbySkater
var _entrance := Vector2i.ZERO
var _hint := PanelContainer.new()  # Tutorial hint card
var _hint_label: Label
var _hint_key := ""
var _hints_seen: Array = []
var _ui := CanvasLayer.new()  # Above the rink's own overlay (vignette, fade: layer 1)
var _shade: TextureRect
var _menu: VBoxContainer
var _slabs: Dictionary = {}  # sheet key -> menu Button
var _status_button: Button
var _account_button: Button
var _language_button: Button
var _offline_banner: PanelContainer
var _online_tag: Label
var _toast := Label.new()  # Connection status written by ClientManager

var _sheet_box := Control.new()  # The sliding panel: frosted backdrop + _sheet
var _sheet: PanelContainer
var _sheet_title: Label
var _sheet_holder: MarginContainer
var _sheet_line: ColorRect
var _sheet_on_close := Callable()
var _sheet_key := ""  # Panel currently open ("" = none)
var _sheet_tween: Tween
var _sheet_back: Button

var _menu_buttons: Array[Button] = []  # Main menu and top bar
var _in_menu := false  # Keyboard and gamepad move the focus in the menus, not the skater
var _opener: Button  # Menu button that opened the sheet: gets the focus back

var account_panel := AccountPanel.new()
var friends_menu := FriendsMenu.new()
var online_menu := OnlineMenu.new()
var basic_panel := BasicPanel.new()
var leaderboard_panel := LeaderboardPanel.new()
var settings_panel := SettingsPanel.new()
var language_panel := LanguagePanel.new()
var skin_menu := SkinMenu.new()
var _skin_button: Button
var _top_bar: HBoxContainer
var _compact_chips := {}  # Top bar Button -> localization key: icon only when the bar would reach the menu
var difficulty_menu := VBoxContainer.new()

@onready var server_button: Button = $Server


func _ready() -> void:
	if ServerManager.mode == ServerManager.Mode.DEDICATED:
		set_process(false)
		set_process_input(false)  # Dedicated server (--server or the hidden Server button): no lobby to show
		return
	AudioManager.play_background_music("menu")
	colors = LobbyStyle.colors(theme_name)
	_build_rink()
	_ui.layer = 2
	add_child(_ui)
	var root := Control.new()
	root.theme = LobbyStyle.make_theme(colors)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(root)
	_build_shade(root)
	_build_menu(root)
	_build_top_bar(root)
	_build_sheet(root)
	_build_hint(root)
	_build_toast(root)
	_fade_from_splash(root)
	server_button.reparent(root)
	server_button.visible = LevelManager.use_local_server

	for panel in [account_panel, friends_menu, online_menu, basic_panel, leaderboard_panel, settings_panel, language_panel, skin_menu, difficulty_menu]:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_difficulty_menu()
	account_panel.account_changed.connect(_on_account_changed)
	friends_menu.status_label = _toast
	online_menu.lobby = self
	for panel in [account_panel, basic_panel, friends_menu, leaderboard_panel, skin_menu]:
		panel.theme_name = theme_name
	leaderboard_panel.play_pressed.connect(open_sheet.bind("online"))
	leaderboard_panel.login_pressed.connect(open_sheet.bind("account"))
	basic_panel.licenses_pressed.connect(open_sheet.bind("licenses"))
	language_panel.language_selected.connect(close_sheet)
	skin_menu.skin_selected.connect(_on_skin_selected)
	settings_panel.look_changed.connect(_rebuild.bind("options"))

	get_viewport().size_changed.connect(_layout)
	LocalizationManager.language_changed.connect(func(_language): update_all_texts())
	GameAPI.login_completed.connect(func(_success, _data, _auto): _update_account_button())
	update_all_texts()
	_layout()
	_layout.call_deferred()  # Again once wrapped labels know their width: containers never shrink by themselves
	KeyNavigation.pointer_used.connect(leave_menu)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	if reopen_sheet != "":
		if _reopen_focus != "":
			enter_menu()
		open_sheet(reopen_sheet)
		reopen_sheet = ""
	else:
		_play_intro()
		if preview_status < 0 and not Input.get_connected_joypads().is_empty():
			enter_menu()

	if GlobalVariables.map_gen_error:
		show_status(LocalizationManager.get_text("game_map_generation_error"))
		GlobalVariables.map_gen_error = false
	if GlobalVariables.exit_message_key != "":
		show_status(LocalizationManager.get_text(GlobalVariables.exit_message_key))
		GlobalVariables.exit_message_key = ""
	ClientManager.connection_status_label = _toast
	ClientManager.start_menu_instance = self

	var timer := Timer.new()
	timer.wait_time = STATUS_REFRESH_SECONDS
	timer.timeout.connect(refresh_server_status)
	add_child(timer)
	timer.start()
	refresh_server_status()


func _process(delta: float) -> void:
	var scrolling := Input.get_axis("ui_up", "ui_down")
	if _sheet_key in TEXT_SHEETS and scrolling != 0.0:  # Writing the position would stop a finger's drag
		_sheet_holder.get_parent().scroll_vertical += roundi(scrolling * TEXT_SCROLL_SPEED * delta)
	# A match is being prepared (connecting, waiting for the second player): no new requests
	online_menu.set_busy(not ClientManager.current_room_id.is_empty() and not ClientManager.is_friends_session)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		# Panel contents are only in the tree while shown: free the others with the lobby
		for panel in [account_panel, friends_menu, online_menu, basic_panel, leaderboard_panel, settings_panel, language_panel, skin_menu, difficulty_menu]:
			if is_instance_valid(panel) and not panel.is_inside_tree():
				panel.free()


#region RINK

func _build_rink() -> void:
	"""The background: a real level tilemap (theme, shaders, snow) and the real player on it"""
	_world.scale = Vector2.ONE * RINK_SCALE
	_world.y_sort_enabled = true  # Walls and the skater are drawn in row order (LevelTileMap)
	add_child(_world)
	_tilemap = load(GlobalVariables.tilemap_path).instantiate()
	_entrance = _tilemap.build(RINK)
	_tilemap.apply_theme(theme_name)
	_world.add_child(_tilemap)

	var player: Node = load(GlobalVariables.player_offline_path).instantiate()
	player.get_node("PlayerCam").free()  # No camera, no in-game menu: the lobby is the screen
	player.set_script(LobbySkater)
	_skater = player
	_skater.tilemap = _tilemap
	_skater.input_enabled = func(): return _sheet_key == "" and not _in_menu
	_skater.rink_event.connect(_on_rink_event)
	_skater.finished.connect(_on_skater_finished)
	_skater.reset_on(RINK, _entrance)
	_world.add_child(_skater)


func _on_skater_finished() -> void:
	"""Hole or exit: rebuild the rink (broken ice comes back) and start again from the entrance"""
	await get_tree().create_timer(0.4).timeout
	if not is_inside_tree():
		return
	_tilemap.build(RINK)
	_tilemap.apply_theme(theme_name)
	_skater.reset_on(RINK, _entrance)


func _on_rink_event(kind: String) -> void:
	"""Explain each mechanic the first time it happens (until the tutorial was finished in an earlier run)"""
	if _hint_key == "" or kind in _hints_seen:
		return
	_hints_seen.append(kind)
	_show_hint("lobby_hint_" + kind)
	if kind == "exit" and not tutorial_done:
		_finish_tutorial()


func _show_hint(key: String) -> void:
	_hint_key = key
	_hint_label.text = LocalizationManager.get_text(key)
	_hint.visible = _sheet_key == ""
	_hint.modulate.a = 0.0
	create_tween().tween_property(_hint, "modulate:a", 1.0, 0.25)
	_layout.call_deferred()  # The card's height follows its text


func _finish_tutorial() -> void:
	"""Exit reached: remember it (no hints in the next runs) and point at Quick play"""
	tutorial_done = true
	if preview_status < 0:  # Screenshot tool: never touch the real settings
		var config := ConfigFile.new()
		config.load(SETTINGS_PATH)
		config.set_value("lobby", "tutorial_done", true)
		config.save(SETTINGS_PATH)
	var pulse := create_tween().set_loops(3)
	pulse.tween_property(_slabs["quick"], "modulate", Color(1.35, 1.35, 1.35), 0.35)
	pulse.tween_property(_slabs["quick"], "modulate", Color.WHITE, 0.35)


static func _load_tutorial_done() -> bool:
	var config := ConfigFile.new()
	return config.load(SETTINGS_PATH) == OK and config.get_value("lobby", "tutorial_done", false)

#endregion

#region LAYOUT

func _build_shade(root: Control) -> void:
	"""Darkens the left of the rink so the menu reads well"""
	_shade = TextureRect.new()
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.gradient.colors = PackedColorArray([Color(colors.background, 0.93), Color(colors.background, 0.6), Color(colors.background, 0)])
	gradient.width = 256
	gradient.height = 4
	_shade.texture = gradient
	_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shade.stretch_mode = TextureRect.STRETCH_SCALE
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_shade)


func _build_menu(root: Control) -> void:
	_menu = VBoxContainer.new()
	_menu.custom_minimum_size.x = MENU_WIDTH  # Wrapped labels get their real width from the start
	_menu.add_theme_constant_override("separation", 12)
	_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_menu)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 14)
	_menu.add_child(title_row)
	title_row.add_child(LobbyStyle.picture(LOGO, 72))
	title_row.add_child(LobbyStyle.wordmark(MENU_WIDTH - 72 - 14))
	var tagline := _label("lobby_tagline", "AccentLabel")
	_menu.add_child(tagline)

	var spacer := Control.new()
	spacer.custom_minimum_size.y = 6
	_menu.add_child(spacer)
	_menu.add_child(_slab("quick", "lobby_quick_play", "lobby_quick_play_desc"))
	if show_friends:
		_menu.add_child(_slab("friends", "game_play_with_friend", "lobby_friends_desc"))
	var online := _slab("online", "lobby_online", "lobby_online_desc")
	_online_tag = online.get_meta("desc")
	_menu.add_child(online)

	_offline_banner = PanelContainer.new()
	_offline_banner.theme_type_variation = "BannerPanel"
	var banner_label := _label("lobby_offline_hint" if show_friends else "lobby_offline_hint_no_friends", "MutedLabel")
	banner_label.add_theme_color_override("font_color", colors.text)
	_offline_banner.add_child(banner_label)
	_menu.add_child(_offline_banner)

	var links := HBoxContainer.new()
	links.add_theme_constant_override("separation", 4)
	for entry in [["options", "menu_options"], ["info", "menu_info"], ["credits", "menu_credits"]]:
		links.add_child(_tr(_button("", "FlatButton", open_sheet.bind(entry[0])), entry[1]))
	links.add_child(_tr(_button("", "FlatButton", _on_quit_pressed), "menu_quit"))
	_menu.add_child(links)


func _slab(key: String, title_key: String, desc_key: String) -> Button:
	"""A main menu entry: mode icon, name and one line of description; the whole slab is the button"""
	var slab := _button("", "MenuSlab", open_sheet.bind(key))
	slab.custom_minimum_size = Vector2(MENU_WIDTH, 88)
	slab.toggle_mode = true  # Pressed look while its panel is open
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 0)
	row.offset_left = 22
	row.offset_right = -18
	slab.add_child(row)
	var icon := LobbyStyle.picture(MODE_ICONS[key], 60)
	row.add_child(icon)
	var texts := VBoxContainer.new()
	texts.add_theme_constant_override("separation", 2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(texts)
	var heading := _label(title_key, "SlabLabel")
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	var desc := _label(desc_key, "MutedLabel")
	desc.autowrap_mode = TextServer.AUTOWRAP_OFF
	desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	texts.add_child(heading)
	texts.add_child(desc)
	var chevron := Label.new()
	chevron.text = ">"
	chevron.theme_type_variation = "SlabLabel"
	chevron.add_theme_color_override("font_color", colors.accent)
	chevron.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chevron)
	for control in [row, icon, texts, heading, desc, chevron]:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The content leans right when the slab lights up
	var lean := func(on: bool): create_tween().tween_property(row, "offset_left", 32.0 if on else 22.0, 0.12)
	slab.mouse_entered.connect(lean.bind(true))
	slab.mouse_exited.connect(func(): lean.call(slab.button_pressed or slab.has_focus()))
	slab.focus_entered.connect(lean.bind(true))
	slab.focus_exited.connect(func(): lean.call(slab.button_pressed))
	slab.toggled.connect(func(on): lean.call(on or slab.has_focus()))
	slab.set_meta("desc", desc)
	_slabs[key] = slab
	return slab


func _build_top_bar(root: Control) -> void:
	var bar := HBoxContainer.new()
	bar.name = "TopBar"
	bar.add_theme_constant_override("separation", 10)
	bar.alignment = BoxContainer.ALIGNMENT_END
	_top_bar = bar
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, MARGIN)
	bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(bar)
	_status_button = _button("", "ChipButton", refresh_server_status.bind(true))
	_status_button.icon = LobbyStyle.dot_texture(14)
	bar.add_child(_status_button)
	_skin_button = _button("", "ChipButton", open_sheet.bind("skin"))
	_compact_chips[_skin_button] = "skin_title"
	_skin_button.icon = SkinMenu.preview(PlayerSkins.selected(), 1, true)
	_skin_button.texture_filter = PlayerSkins.TEXTURE_FILTER
	bar.add_child(_skin_button)
	var leaderboard_button := _button("", "ChipButton", open_sheet.bind("leaderboard"))
	_compact_chips[leaderboard_button] = "game_leaderboard"
	leaderboard_button.icon = LobbyStyle.podium_icon(colors.accent)
	bar.add_child(leaderboard_button)
	_language_button = _button("", "ChipButton", open_sheet.bind("language"))
	bar.add_child(_language_button)
	_account_button = _button("", "ChipButton", open_sheet.bind("account"))
	_account_button.icon = LobbyStyle.person_icon(colors.accent)
	bar.add_child(_account_button)


func _build_sheet(root: Control) -> void:
	"""The panel every sub-menu opens in: blurred rink behind (frosted glass), title, Back, scrolling body"""
	root.add_child(_sheet_box)
	var frost := ColorRect.new()
	frost.material = ShaderMaterial.new()
	frost.material.shader = preload("res://art/shader/frost.gdshader")
	frost.set_anchors_preset(Control.PRESET_FULL_RECT)
	frost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet_box.add_child(frost)
	_sheet_box.resized.connect(func(): frost.material.set_shader_parameter("rect_size", _sheet_box.size))
	_sheet = PanelContainer.new()
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet_box.add_child(_sheet)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_sheet.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_sheet_title = Label.new()
	_sheet_title.theme_type_variation = "HeadingLabel"
	_sheet_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sheet_title.clip_text = true
	header.add_child(_sheet_title)
	_sheet_back = _tr(_button("", "ChipButton", close_sheet), "menu_back")
	_menu_buttons.erase(_sheet_back)
	_sheet_back.focus_mode = Control.FOCUS_ALL
	header.add_child(_sheet_back)
	_sheet_line = ColorRect.new()
	_sheet_line.color = Color(colors.accent, 0.6)
	_sheet_line.custom_minimum_size.y = 2
	column.add_child(_sheet_line)
	var scroll := TouchScroll.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	_sheet_holder = MarginContainer.new()
	_sheet_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_sheet_holder)
	_sheet_box.hide()


func _build_hint(root: Control) -> void:
	"""Tutorial card over the bottom of the rink"""
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.add_theme_stylebox_override("panel", LobbyStyle.box(Color(colors.background, 0.82), 16, 18, 12, Color(colors.accent, 0.6), 1))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	_hint.add_child(column)
	column.add_child(_label("lobby_hint_title", "AccentLabel"))
	_hint_label = Label.new()
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.add_theme_font_size_override("font_size", Settings.font_size(20))
	column.add_child(_hint_label)
	root.add_child(_hint)
	_hint.visible = not tutorial_done
	if not tutorial_done:
		_show_hint("lobby_hint_move_touch" if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios") else "lobby_hint_move_keys")


func _build_toast(root: Control) -> void:
	_toast.theme_type_variation = "ToastLabel"
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.mouse_filter = Control.MOUSE_FILTER_STOP
	_toast.gui_input.connect(func(event): if event is InputEventMouseButton and event.pressed: _toast.hide())  # Tap to dismiss
	_toast.hide()
	root.add_child(_toast)


func _layout() -> void:
	"""Place everything for the current viewport size (landscape; narrow windows still work)"""
	var area := get_viewport_rect().size
	_fit_top_bar()
	var rink_size := Vector2(RINK[0].length(), RINK.size()) * TILE * RINK_SCALE
	_world.position = Vector2(area.x - rink_size.x, (area.y - rink_size.y) / 2.0).round()
	_shade.position = Vector2.ZERO
	_shade.size = Vector2(minf(area.x, MENU_WIDTH * 2.2), area.y)
	_menu.position = Vector2(MARGIN, MARGIN)
	_menu.size = Vector2(MENU_WIDTH, area.y - 2 * MARGIN)
	_menu.alignment = BoxContainer.ALIGNMENT_CENTER
	var toast_width := minf(area.x - 2 * MARGIN, 640.0)
	_toast.size = Vector2(toast_width, 0)
	_toast.position = Vector2((area.x - toast_width) / 2.0, area.y - MARGIN - 64)
	var hint_width := minf(area.x - (MARGIN + MENU_WIDTH + MARGIN) - MARGIN, 600.0)
	_hint.size = Vector2(hint_width, 0)
	_hint.position = Vector2(area.x - MARGIN - hint_width, area.y - MARGIN - _hint.get_combined_minimum_size().y)
	if _sheet_key != "":
		_place_sheet(true)


func _fit_top_bar() -> void:
	"""Long texts (French, German, "Server offline"...) on a narrow window: the Character and Leaderboards
	chips drop their text (it stays as tooltip) instead of running into the menu"""
	for chip in _compact_chips:
		chip.text = LocalizationManager.get_text(_compact_chips[chip])
		chip.tooltip_text = chip.text
	var free_width := get_viewport_rect().size.x - 2 * MARGIN - MENU_WIDTH - 16
	if _top_bar.get_combined_minimum_size().x > free_width:
		for chip in _compact_chips:
			chip.text = ""
	_top_bar.reset_size()
	_top_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, MARGIN)


func _sheet_rect() -> Rect2:
	"""Right of the menu; over it when the window is too narrow for both"""
	var area := get_viewport_rect().size
	var top := MARGIN + 56
	var width := minf(PANEL_WIDTH, area.x - 2 * MARGIN)
	var free_width := area.x - (MARGIN + MENU_WIDTH + MARGIN) - MARGIN
	if free_width >= 420:
		width = minf(PANEL_WIDTH, free_width)
	return Rect2(area.x - MARGIN - width, top, width, area.y - top - MARGIN)


func _place_sheet(instant: bool) -> void:
	var rect := _sheet_rect()
	_sheet_box.size = rect.size
	if _sheet_tween:
		_sheet_tween.kill()
	if instant:
		_sheet_box.position = rect.position
		_sheet_box.modulate.a = 1.0
		return
	_sheet_box.position = rect.position + Vector2(80, 0)
	_sheet_box.modulate.a = 0.0
	_sheet_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_sheet_tween.tween_property(_sheet_box, "position", rect.position, SLIDE_SECONDS)
	_sheet_tween.tween_property(_sheet_box, "modulate:a", 1.0, SLIDE_SECONDS)


func _fade_from_splash(root: Control) -> void:
	"""First lobby after launch: start from the boot splash colour, so the splash dissolves into the lobby"""
	if not _first_show or preview_status >= 0:
		return
	_first_show = false
	var cover := ColorRect.new()
	cover.color = ProjectSettings.get_setting("application/boot_splash/bg_color")
	cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cover)
	var tween := create_tween()
	tween.tween_property(cover, "modulate:a", 0.0, 0.6).set_delay(0.1)
	tween.tween_callback(cover.queue_free)


func _play_intro() -> void:
	"""The menu entries glide in one after the other"""
	var delay := 0.0
	for child in _menu.get_children():
		child.modulate.a = 0.0
		var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_interval(delay)
		tween.tween_property(child, "modulate:a", 1.0, 0.35)
		delay += 0.06

#endregion

#region SHEETS

func open_sheet(key: String) -> void:
	"""Open a sub-menu in the side panel: quick, friends, online, account, options, language, skin, info, credits,
	licenses, leaderboard. Opening the one already open closes it."""
	AudioManager.play_ui_sound("click")
	if key == _sheet_key:
		close_sheet()
		return
	AudioManager.play_ui_sound("sheet_open")
	var was_open := _sheet_key != ""
	var focused := get_viewport().gui_get_focus_owner()
	if focused is Button and focused in _menu_buttons:  # A typed array refuses to look for another type
		_opener = focused
	_close_current()
	var title_key := ""
	var content: Control
	match key:
		"quick":
			title_key = "lobby_quick_play"
			content = difficulty_menu
		"friends":
			title_key = "game_play_with_friend"
			content = friends_menu
			friends_menu.open()
			_sheet_on_close = friends_menu.close
		"online":
			title_key = "lobby_online"
			content = online_menu
			online_menu.open()
			_sheet_on_close = online_menu.close
		"account":
			title_key = "account_title"
			content = account_panel
			account_panel.open()
		"language":
			title_key = "language_title"
			content = language_panel
		"skin":
			title_key = "skin_title"
			content = skin_menu
		"options":
			title_key = "options_title"
			content = settings_panel
			settings_panel.open()
		"info":
			title_key = "info_title"
			content = basic_panel
			basic_panel.show_info()
		"credits":
			title_key = "credits_title"
			content = basic_panel
			basic_panel.show_credits()
		"licenses":  # From the credits
			title_key = "licenses_title"
			content = basic_panel
			basic_panel.show_licenses()
		"leaderboard":
			title_key = "leaderboard_title"
			content = leaderboard_panel
			leaderboard_panel.show_board("ranked")
	_sheet_key = key
	for slab_key in _slabs:
		_slabs[slab_key].set_pressed_no_signal(slab_key == key)
		_slabs[slab_key].toggled.emit(slab_key == key)
	_sheet_title.set_meta("key", title_key)
	_sheet_title.text = LocalizationManager.get_text(title_key)
	var fills := content == leaderboard_panel  # As tall as the sheet, with its own list to scroll; the others scroll whole
	_sheet_line.visible = not fills
	_sheet_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL if fills else Control.SIZE_FILL
	_sheet_holder.add_theme_constant_override("margin_right", 0 if fills else 10)
	_sheet_holder.add_child(content)
	_sheet_holder.get_parent().scroll_vertical = 0  # Not where the previous sheet was left
	_sheet_box.show()
	_hint.hide()
	_place_sheet(was_open)
	if _in_menu:
		_focus_sheet()


func close_sheet() -> void:
	if _sheet_key == "":
		return
	if _sheet_key == "licenses":  # One page deeper than the others
		open_sheet("credits")
		return
	AudioManager.play_ui_sound("click")
	AudioManager.play_ui_sound("sheet_close")
	_close_current()
	_sheet_key = ""
	for slab in _slabs.values():
		slab.set_pressed_no_signal(false)
		slab.toggled.emit(false)
	if _sheet_tween:
		_sheet_tween.kill()
	_sheet_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_sheet_tween.tween_property(_sheet_box, "position:x", _sheet_box.position.x + 80, SLIDE_SECONDS * 0.7)
	_sheet_tween.tween_property(_sheet_box, "modulate:a", 0.0, SLIDE_SECONDS * 0.7)
	_sheet_tween.chain().tween_callback(_sheet_box.hide)
	_hint.visible = _hint_key != ""
	if _in_menu:
		enter_menu(_opener)
	else:
		get_viewport().gui_release_focus()  # The sheet is still fading out


func _close_current() -> void:
	"""Run the open panel's close action and take its content out of the panel"""
	if _sheet_on_close.is_valid():
		_sheet_on_close.call()
	_sheet_on_close = Callable()
	for child in _sheet_holder.get_children():
		_sheet_holder.remove_child(child)


func enter_menu(button: Button = null) -> void:
	"""The keys move the focus in the menus from now on"""
	_in_menu = true
	for menu_button in _menu_buttons:
		menu_button.focus_mode = Control.FOCUS_ALL
	(button if button else _slabs["quick"]).grab_focus()


func leave_menu() -> void:
	"""The keys move the skater (also after a click or a tap)"""
	_in_menu = false
	for button in _menu_buttons:
		button.focus_mode = Control.FOCUS_NONE  # Drops the focus too


func _focus_sheet() -> void:
	await get_tree().process_frame  # Laid out: focusing scrolls to the control
	if not is_inside_tree():
		return
	var remembered := _sheet_holder.find_child(_reopen_focus, true, false) as Control if _reopen_focus != "" else null
	_reopen_focus = ""
	if remembered:
		remembered.grab_focus()
	elif _sheet_key != "" and not KeyNavigation.focus_first(_sheet_holder):
		_sheet_back.grab_focus()


func _on_joy_connection_changed(_device: int, connected: bool) -> void:
	if connected and _sheet_key == "":
		enter_menu()


func _input(event: InputEvent) -> void:
	var used := false
	if _sheet_key in TEXT_SHEETS and (event.is_action("ui_up") or event.is_action("ui_down")):
		used = true  # Scrolls in _process
	elif _sheet_key != "":
		used = KeyNavigation.start_focus(event, _sheet_holder)
	elif _in_menu and event.is_action_pressed("ui_cancel"):
		leave_menu()
		used = true
	elif not _in_menu and (event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_focus_next")):
		enter_menu()
		used = true
	if used:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _sheet_key != "":
		close_sheet()
		get_viewport().set_input_as_handled()

#endregion

#region SERVER STATUS

func refresh_server_status(force := false) -> void:
	"""Ask the backend's health endpoint (GameAPI caches it for 30 s)"""
	if preview_status >= 0:
		_set_server_status(preview_status)
		return
	if LevelManager.use_local_server:
		_set_server_status(ServerStatus.LOCAL)
		return
	if force:
		AudioManager.play_ui_sound("click")
		GameAPI.last_api_check = 0.0
		_set_server_status(ServerStatus.CHECKING)
	var online: bool = await GameAPI.check_api_status()
	if is_inside_tree():
		_set_server_status(ServerStatus.ONLINE if online else ServerStatus.OFFLINE)


func _set_server_status(status: ServerStatus) -> void:
	server_status = status
	var key: String = ["lobby_server_checking", "lobby_server_online", "lobby_server_offline", "lobby_server_local"][status]
	var dot: Color = [colors.checking, colors.online, colors.offline, colors.online][status]
	_status_button.text = LocalizationManager.get_text(key)
	for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		_status_button.add_theme_color_override(state, dot)
	var offline := status == ServerStatus.OFFLINE
	_offline_banner.visible = offline
	_online_tag.text = LocalizationManager.get_text("lobby_server_offline" if offline else "lobby_online_desc")
	_online_tag.add_theme_color_override("font_color", colors.offline if offline else colors.muted)
	online_menu.set_server_online(not offline)
	_fit_top_bar()  # The status text changed length


func is_server_offline() -> bool:
	return server_status == ServerStatus.OFFLINE

#endregion

#region TEXTS AND HELPERS

func update_all_texts() -> void:
	for entry in _texts:
		if is_instance_valid(entry[0]):
			entry[0].set(entry[1], LocalizationManager.get_text(entry[2], entry[3] if entry.size() > 3 else []))
	_language_button.text = LocalizationManager.get_short_code()
	if _sheet_title.has_meta("key"):
		_sheet_title.text = LocalizationManager.get_text(_sheet_title.get_meta("key"))
	if _hint_key != "":
		_hint_label.text = LocalizationManager.get_text(_hint_key)
	_update_account_button()
	_set_server_status(server_status)


func _update_account_button() -> void:
	_account_button.text = str(ClientManager.user_data.get("username", "")) if ClientManager.is_logged_in else LocalizationManager.get_text("account_login")
	_fit_top_bar()


func _on_skin_selected(skin: String) -> void:
	"""The rink's skater and the top bar chip wear the new skin at once; the server shows it in the leaderboards.
	The sheet stays open, to see the character and try the others"""
	_skater.set_skin(skin)
	_skin_button.icon = SkinMenu.preview(skin, 1, true)
	GameAPI.sync_skin()


func _top_bar_has(key: String) -> bool:
	"""Tests: a top bar chip shows this localization key"""
	return key in _compact_chips.values()


func _rebuild(sheet_to_reopen: String) -> void:
	"""Build the lobby again (theme, text size...), with the same sheet open"""
	reopen_sheet = sheet_to_reopen
	var focused := get_viewport().gui_get_focus_owner()
	_reopen_focus = str(focused.name) if _in_menu and focused else ""
	get_tree().reload_current_scene.call_deferred()


func _on_account_changed() -> void:
	_update_account_button()
	online_menu.refresh()


func _tr(node: Object, key: String, property := "text") -> Object:
	"""Set a localized property and keep it updated when the language changes"""
	_texts.append([node, property, key])
	node.set(property, LocalizationManager.get_text(key))
	return node


func _button(key: String, variation: String, on_pressed: Callable) -> Button:
	var button := Button.new()
	if key != "":
		_tr(button, key)
	button.theme_type_variation = variation
	if variation in ["MenuSlab", "FlatButton", "ChipButton"]:
		button.focus_mode = Control.FOCUS_NONE  # Until enter_menu(): the arrow keys / WASD move the skater
		_menu_buttons.append(button)
	button.pressed.connect(on_pressed)
	return button


func _label(key: String, variation: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tr(label, key)
	return label


func show_status(message: String) -> void:
	_toast.text = message
	_toast.show()

#endregion

#region GAME ACTIONS

func _build_difficulty_menu() -> void:
	difficulty_menu.add_child(_label("lobby_quick_play_hint", "MutedLabel"))
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 10)
	difficulty_menu.add_child(cards)
	for difficulty in DIFFICULTIES:
		cards.add_child(_difficulty_card(difficulty))


func _difficulty_card(difficulty: String) -> Button:
	"""An example of the maps to expect, the name and the numbers; the whole card is the button"""
	var card := _button("", "Button", start_training.bind(difficulty))
	card.name = difficulty
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fill := LobbyStyle.block_color(colors)
	var fills := {"normal": fill, "hover": fill.lightened(0.12), "pressed": fill.darkened(0.15)}
	for state in fills:
		var style := LobbyStyle.box(fills[state], LobbyStyle.RADIUS, 0, 0, DIFFICULTIES[difficulty].color)
		style.border_width_top = 6
		card.add_theme_stylebox_override(state, style)
	var margin := MarginContainer.new()
	var margins := {"margin_left": 9, "margin_right": 9, "margin_top": 15, "margin_bottom": 10}
	for side in margins:
		margin.add_theme_constant_override(side, margins[side])
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.minimum_size_changed.connect(func(): card.custom_minimum_size.y = margin.get_combined_minimum_size().y)
	card.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	margin.add_child(column)
	column.add_child(MiniMap.new(MiniMap.EXAMPLES[difficulty], theme_name))
	var heading := _label("difficulty_" + difficulty, "EntryLabel")
	var size_label := _label("quick_map_" + difficulty, "MutedLabel")
	size_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	LobbyStyle.fit(size_label, 19, 14)
	var moves := Label.new()
	moves.theme_type_variation = "MutedLabel"
	moves.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_texts.append([moves, "text", "quick_moves", [Map_gen.get_difficulty_config(DIFFICULTIES[difficulty].level).min_moves]])
	for label in [heading, size_label, moves]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(label)
	for control in [margin, column]:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return card


func start_training(difficulty: String) -> void:
	AudioManager.play_ui_sound("start")
	LevelManager.is_ranked_mode = false
	LevelManager.difficulty_type = difficulty
	LevelManager.new_map = true
	get_tree().change_scene_to_file(GlobalVariables.loading_screen_path)


func require_login() -> bool:
	"""Online modes need an account (except against a local test server): open the account panel if missing"""
	if ClientManager.is_logged_in or LevelManager.use_local_server:
		return true
	if _sheet_key != "account":
		open_sheet("account")
	account_panel.show_login_required()
	return false


func _on_quit_pressed() -> void:
	AudioManager.play_ui_sound("click")
	ClientManager.quit_connection()
	get_tree().quit()


func _on_server_pressed() -> void:
	ServerManager.start_dedicated_server()
	get_tree().reload_current_scene()  # Comes back without the lobby (see _ready)


func authentication_successfull(player_data: Dictionary) -> void:
	GlobalVariables.d_info("Authentication successful: " + str(player_data.get("username", "")), "AUTHENTICATION")


func authentication_failed(status: String) -> void:
	"""The game server refused our access token: log out only if the session itself is gone"""
	GlobalVariables.d_warning("Authentication failed: " + str(status), "AUTHENTICATION")
	var result: Dictionary = await GameAPI.refresh_session()
	if not is_inside_tree():
		return
	if result.success or result.code != "invalid_token":
		show_status(LocalizationManager.get_text("connection_error", [status]))
		return
	GameAPI.handle_token_expiration()
	_update_account_button()
	require_login()

#endregion
