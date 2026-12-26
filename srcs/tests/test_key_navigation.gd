extends RefCounted
# Menus and game with keyboard and gamepad only, through real input events: rink <-> menu, sheets, scrolling text,
# in-game menu, moves with the stick, camera with the right stick and the triggers. Run through tests/run_tests.gd.

var failures := 0
var tree: SceneTree


func run() -> int:
	tree = Engine.get_main_loop()
	var settings_path: String = Settings.path
	var values: Dictionary = Settings._values.duplicate()
	Settings.path = "user://test_key_navigation.cfg"
	Settings._values = Settings.DEFAULTS.duplicate()
	Settings._values.level_intro = false
	await _test_lobby()
	await _test_level()
	DirAccess.remove_absolute(Settings.path)
	Settings.path = settings_path
	Settings._values = values
	KeyNavigation.active = false
	return failures


func _test_lobby() -> void:
	var lobby: Control = load(GlobalVariables.start_menu_path).instantiate()
	lobby.preview_status = 1
	lobby.show_friends = true
	tree.root.add_child(lobby)
	tree.current_scene = lobby
	await tree.process_frame
	check(_focused() == null and lobby._skater.should_process_input(), "the lobby starts on the rink")
	await _key(KEY_ENTER)
	check(_focused() == lobby._slabs["quick"] and not lobby._skater.should_process_input() and lobby._sheet_key == "", "Enter goes to the menu")
	await _key(KEY_DOWN)
	check(_focused() == lobby._slabs["friends"], "the arrows move the focus")
	check(lobby._skater.action_state == PlayerBase.ActionState.IDLE, "not the skater")
	await _pad(JOY_BUTTON_A)
	check(lobby._sheet_key == "friends" and lobby._sheet_box.is_ancestor_of(_focused()), "A opens the sheet, with the focus in it")
	await _pad(JOY_BUTTON_B)
	check(lobby._sheet_key == "" and _focused() == lobby._slabs["friends"], "B closes it, the focus returns to its entry")
	await _pad(JOY_BUTTON_B)
	check(_focused() == null and lobby._skater.should_process_input(), "B again goes back to the rink")

	# Every menu button can be reached with the directions
	await _pad(JOY_BUTTON_A)
	var reached := {_focused(): true}
	var queue := [_focused()]
	while not queue.is_empty():
		var from: Control = queue.pop_back()
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			var next: Control = from.find_valid_focus_neighbor(side)
			if next and not reached.has(next):
				reached[next] = true
				queue.append(next)
	for button in lobby._menu_buttons:
		check(reached.has(button), "reachable: %s" % (button.text if button.text != "" else str(button)))

	# Long settings sheet: down to the last row, always in view; choices with Enter
	lobby.open_sheet("options")
	await tree.process_frame
	await tree.process_frame
	var scroll: ScrollContainer = lobby._sheet_holder.get_parent()
	check(_focused() is HSlider and scroll.scroll_vertical < 60, "options start on the first slider, at the top: %d" % scroll.scroll_vertical)
	var volume: float = _focused().value
	await _key(KEY_LEFT)
	check(_focused().value < volume, "left lowers it")
	await _key(KEY_RIGHT)
	for step in 20:
		await _key(KEY_DOWN)
		check(scroll.get_global_rect().grow(1).encloses(_focused().get_global_rect()), "in view: %s" % _focused().name)
	check(str(_focused().name).begins_with("high_contrast"), "down to the last setting: %s" % _focused().name)
	await _key(KEY_ESCAPE)

	# Text sheet: down scrolls
	lobby.open_sheet("info")
	await tree.process_frame
	await tree.process_frame
	check(_focused() == lobby._sheet_back, "a page of text focuses Back")
	Input.action_press("ui_down")
	for frame in 20:
		await tree.process_frame
	Input.action_release("ui_down")
	check(scroll.scroll_vertical > 0 and _focused() == lobby._sheet_back, "down scrolls it")
	await _key(KEY_ENTER)
	check(lobby._sheet_key == "", "Enter on Back closes it")

	# A tap gives the arrows back to the skater
	var tap := InputEventScreenTouch.new()
	tap.pressed = true
	tap.position = Vector2(1100, 600)
	await _send(tap)
	tap = tap.duplicate()
	tap.pressed = false
	await _send(tap)
	check(_focused() == null and lobby._skater.should_process_input(), "a tap leaves the menu")

	# Sheet opened with the pointer: no focus until a key is pressed
	lobby.open_sheet("quick")
	await tree.process_frame
	check(_focused() == null, "a sheet opened by touch shows no focus")
	await _key(KEY_DOWN)
	check(_focused() != null and lobby._sheet_box.is_ancestor_of(_focused()), "the first key gives it one")
	await _key(KEY_ESCAPE)
	check(lobby._sheet_key == "" and _focused() == null, "and closing it returns to the rink")

	# Stick: one flick, one move, however many events it sends
	var start: Vector2 = lobby._skater.current_grid_position
	await _stick(JOY_AXIS_LEFT_X, 0.4)
	check(lobby._skater.action_state == PlayerBase.ActionState.IDLE, "a small tilt does nothing")
	await _stick(JOY_AXIS_LEFT_X, 0.9)
	check(lobby._skater.action_state == PlayerBase.ActionState.MOVE, "a flick moves the skater")
	for frame in 300:
		await tree.physics_frame
		if lobby._skater.action_state == PlayerBase.ActionState.IDLE:
			break
	var stop: Vector2 = lobby._skater.current_grid_position
	lobby._skater.move_direction = PlayerBase.MoveDirection.NONE
	await _stick(JOY_AXIS_LEFT_X, 0.95)
	check(stop != start and lobby._skater.move_direction == PlayerBase.MoveDirection.NONE, "held, it does not try again")
	await _stick(JOY_AXIS_LEFT_X, 0.0)
	await _stick(JOY_AXIS_LEFT_Y, -1.0)
	check(lobby._skater.action_state == PlayerBase.ActionState.MOVE, "another flick, another move")
	await _stick(JOY_AXIS_LEFT_Y, 0.0)
	tree.current_scene = null
	lobby.free()


func _test_level() -> void:
	var main_map_only: bool = LevelManager.play_always_with_main_map
	LevelManager.play_always_with_main_map = true
	var grid := []
	for y in 40:
		grid.append("M" + "G".repeat(48) + "M" if y > 0 and y < 39 else "M".repeat(50))
	grid[20][25] = "I"
	grid[1][48] = "E"
	MapManager.set_map_grid(grid)
	var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	LevelManager.player_spawn_position = tilemap.build(MapManager.get_map_grid())
	LevelManager.tilemap = tilemap
	var level: LevelOffline = load(GlobalVariables.level_offline_path).instantiate()
	tree.root.add_child(level)
	tree.current_scene = level
	await tree.process_frame
	var cam: PlayerCam = tree.root.get_camera_2d()
	var panel: OptionPanel = cam.option_panel
	panel.current_scene = level
	await _pad(JOY_BUTTON_B)
	check(not panel.is_open(), "B does not open the menu while playing")
	await _pad(JOY_BUTTON_START)
	check(panel.is_open() and _focused() == panel.continue_button, "Start opens it on Continue")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	check(panel._view == OptionPanel.View.CONFIRM and _focused() == panel.no_button, "Retry asks first, starting from No")
	await _pad(JOY_BUTTON_A)
	check(panel._view == OptionPanel.View.PAUSE and _focused() == panel.continue_button, "No goes back")
	await _pad(JOY_BUTTON_B)
	check(not panel.is_open() and _focused() == null, "B closes it")

	var before := cam.global_position
	await _stick(JOY_AXIS_RIGHT_X, 0.28)
	await _stick(JOY_AXIS_TRIGGER_RIGHT, 0.28)
	for frame in 10:
		await tree.process_frame
	check(cam.mode == PlayerCam.Mode.FOLLOW and cam.zoom.x == 1.0, "a worn stick at rest does not move the view: %s %s" % [cam.mode, cam.zoom.x])
	await _stick(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _stick(JOY_AXIS_RIGHT_X, 1.0)
	for frame in 20:
		await tree.process_frame
	await _stick(JOY_AXIS_RIGHT_X, 0.0)
	check(cam.mode == PlayerCam.Mode.FREE and cam.global_position.x > before.x, "the right stick moves the view")
	await _pad(JOY_BUTTON_RIGHT_STICK)
	check(cam.mode == PlayerCam.Mode.FOLLOW, "pressing it goes back to the player")
	# A pad without a right stick: Select, then the directions
	before = cam.global_position
	var player: PlayerBase = level.find_children("*", "PlayerBase", true, false)[0]
	var cell := player.current_grid_position
	await _pad(JOY_BUTTON_BACK)
	check(panel.is_camera_locked(), "Select locks the skater")
	Input.action_press("ui_left")
	for frame in 20:
		await tree.process_frame
	Input.action_release("ui_left")
	await _pad(JOY_BUTTON_DPAD_LEFT)
	check(cam.mode == PlayerCam.Mode.FREE and cam.global_position.x < before.x, "the directions move the view")
	check(player.current_grid_position == cell and player.action_state == PlayerBase.ActionState.IDLE, "not the skater")
	await _pad(JOY_BUTTON_BACK)
	check(not panel.is_camera_locked() and cam.mode == PlayerCam.Mode.FOLLOW, "Select again goes back to the skater")
	await _stick(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	for frame in 20:
		await tree.process_frame
	await _stick(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	check(cam.zoom.x > 1.0 and cam.mode == PlayerCam.Mode.FOLLOW, "the right trigger zooms in on the player: %s %s" % [cam.zoom.x, cam.mode])
	panel.display_end_game(true)
	await tree.process_frame
	check(_focused() == panel.next_level_button, "won: the focus is on Next level")
	tree.current_scene = null
	level.free()
	LevelManager.wipe_player_list()
	LevelManager.option_panel = null
	LevelManager.play_always_with_main_map = main_map_only


#region HELPERS

func _focused() -> Control:
	return tree.root.gui_get_focus_owner()


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	await tree.process_frame
	await tree.process_frame


func _key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		await _send(event)


func _pad(button: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		await _send(event)


func _stick(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	await _send(event)


func check(condition: bool, what: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", what)

#endregion
