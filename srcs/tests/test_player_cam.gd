extends RefCounted
# Level camera with the real level, player and input events: opening from the exit (once per map, skippable, off in
# the settings, not after a reconnection), free camera with two fingers and with the mouse, one-finger swipes that
# still move the player, a zoom that stays while playing, the button that locks the player, a view that never leaves
# the map at any zoom, and the cave that fills the rest of it. Run through tests/run_tests.gd.

const LANDSCAPE := [Vector2i(1152, 648), Vector2i(1440, 648), Vector2i(1920, 1080), Vector2i(2560, 720)]
const VIEW_CENTER := Vector2(576, 324)

var failures := 0
var tree: SceneTree
var level: LevelOffline
var player: PlayerBase
var cam: PlayerCam


func run() -> int:
	tree = Engine.get_main_loop()
	var settings: Dictionary = Settings._values.duplicate()
	var window_size: Vector2i = tree.root.size
	var settings_path: String = Settings.path
	Settings.path = "user://test_player_cam.cfg"
	var main_map_only: bool = LevelManager.play_always_with_main_map
	tree.root.size = LANDSCAPE[0]
	LevelManager.play_always_with_main_map = true  # No background map generation
	Settings._values = Settings.DEFAULTS.duplicate()

	await _test_intro()
	Settings._values.level_intro = false
	await _test_touch()
	await _test_mouse()
	await _test_zoom_stays()
	await _test_camera_button()
	_close_level()
	Settings._values.camera_zoom = 1.0
	await _test_limits()
	_close_level()
	Settings._values.camera_zoom = 1.0
	Settings._values.level_intro = true
	await _test_online()

	Settings._values = settings
	DirAccess.remove_absolute(Settings.path)
	Settings.path = settings_path
	tree.root.size = window_size
	LevelManager.play_always_with_main_map = main_map_only
	LevelManager.wipe_player_list()
	LevelManager.option_panel = null
	return failures


func _test_intro() -> void:
	PlayerCam._last_intro_map = []
	await _open_level(_map(55, 55))
	check(cam.mode == PlayerCam.Mode.INTRO and cam.blocks_movement(), "a new map opens with the intro")
	check(cam.zoom.x > 1.0 and _on_screen(_exit()) and not _on_screen(player.position), "it starts close on the exit")
	check(not cam.option_panel.visible and cam._follow_button.visible, "no HUD, only the skip hint")
	await _key(KEY_D)
	check(cam.mode == PlayerCam.Mode.FOLLOW and player.action_state == PlayerBase.ActionState.IDLE, "a key skips the intro and moves nobody")
	check(cam.option_panel.visible and player.should_process_input(), "HUD and input are back at once")
	await _key(KEY_D)
	check(player.action_state == PlayerBase.ActionState.MOVE, "the next key moves the player")

	# Whole intro, frame by frame: always inside the map, and it ends exactly where FOLLOW starts
	PlayerCam._last_intro_map = []
	await _open_level(_map(55, 55))
	var smallest := cam.zoom.x
	var inside := true
	for frame in 80:
		cam._process(0.05)
		smallest = minf(smallest, cam.zoom.x)
		inside = inside and _view_is_inside_map()
	check(inside and is_equal_approx(smallest, cam.min_zoom()), "the intro shows the whole map and nothing outside it")
	check(cam.mode == PlayerCam.Mode.FOLLOW and is_equal_approx(cam.zoom.x, 1.0) and _on_screen(player.position), "it ends on the player")

	# Skipped with a tap: neither a swipe nor the first half of a double tap
	PlayerCam._last_intro_map = []
	await _open_level(_map(55, 55))
	await _touch(0, VIEW_CENTER, true)
	await _drag(0, VIEW_CENTER, VIEW_CENTER + Vector2(200, 0))
	await _touch(0, VIEW_CENTER + Vector2(200, 0), false)
	await _touch(0, VIEW_CENTER + Vector2(200, 0), true)
	await _touch(0, VIEW_CENTER + Vector2(200, 0), false)
	check(cam.mode == PlayerCam.Mode.FOLLOW and _is_still() and not cam.option_panel.is_open(), "a tap skips the intro and does nothing else")

	await _open_level(_map(55, 55))
	check(cam.mode == PlayerCam.Mode.FOLLOW, "no intro when the same map is retried")
	Settings._values.level_intro = false
	await _open_level(_map(40, 40))
	check(cam.mode == PlayerCam.Mode.FOLLOW and _on_screen(player.position), "no intro when it is off in the settings")
	Settings._values.level_intro = true
	FriendsSession.link_lost = true
	await _open_level(_map(41, 41))
	check(cam.mode == PlayerCam.Mode.FOLLOW, "no intro after a reconnection")
	FriendsSession.link_lost = false

	await _open_level(_map(42, 42))
	cam.option_panel.display_end_game(true)
	await _frames(2)
	check(cam.mode == PlayerCam.Mode.FOLLOW and cam.option_panel.is_visible_in_tree(), "the end of the match (won by the partner) ends the intro")


func _test_touch() -> void:
	await _open_level(_map(55, 55))
	# Pinch starting close together, as real fingers do
	var left := VIEW_CENTER - Vector2(30, 0)
	var right := VIEW_CENTER + Vector2(30, 0)
	await _touch(0, left, true)
	await _touch(1, right, true)
	for step in 10:
		await _drag(0, left - Vector2(step * 4, 0), left - Vector2(step * 4 + 4, 0))
		await _drag(1, right + Vector2(step * 4, 0), right + Vector2(step * 4 + 4, 0))
	check(cam.mode == PlayerCam.Mode.FOLLOW and absf(cam.zoom.x - 140.0 / 60.0) < 0.01, "spreading two fingers zooms in on the player: %s" % cam.zoom.x)
	await _touch(1, right + Vector2(40, 0), false)
	await _drag(0, left, left + Vector2(300, 0))
	await _touch(0, left + Vector2(300, 0), false)
	check(_is_still(), "the finger lifted last does not swipe")

	# Pan, starting right after: the second first finger is not a double tap
	await _touch(0, left, true)
	await _touch(1, right, true)
	cam._explore(VIEW_CENTER, VIEW_CENTER + Vector2(100, -100), 0.6)
	check(cam.mode == PlayerCam.Mode.FREE, "a longer drag leaves the player")
	var before := cam.global_position
	var zoom_before := cam.zoom.x
	var step := Vector2(-10, 6)
	for i in 10:
		await _drag(0, left + step * i, left + step * (i + 1))
		await _drag(1, right + step * i, right + step * (i + 1))
	check(cam.global_position.distance_to(before - step * 10 / zoom_before) < 0.5 and is_equal_approx(cam.zoom.x, zoom_before),
		"two fingers dragged together move the view: %s -> %s" % [before, cam.global_position])
	await _touch(0, left, false)
	await _touch(1, right, false)
	check(_is_still() and not cam.option_panel.is_open(), "no move and no menu from two fingers")
	check(cam._follow_button.visible, "the button to go back is shown")

	# Back with the button, touched where it is on the screen
	var button := cam._follow_button.get_global_rect().get_center()
	await _touch(0, button, true)
	await _touch(0, button, false)
	check(cam.mode == PlayerCam.Mode.FOLLOW and _is_still(), "the button goes back to the player")
	await _frames(2)
	check(not cam._follow_button.visible, "then it disappears")
	await _settle()
	check(is_equal_approx(cam.zoom.x, zoom_before) and cam.global_position.distance_to(cam.clamp_to_map(player.position, zoom_before)) < 1.0, "the camera glides back at the same zoom")

	# One finger is still a swipe, also from the free camera, and brings the camera back
	cam._explore(VIEW_CENTER, VIEW_CENTER + Vector2(100, 0), 1.0)
	await _touch(0, VIEW_CENTER, true)
	await _drag(0, VIEW_CENTER, VIEW_CENTER + Vector2(60, 0))
	await _touch(0, VIEW_CENTER + Vector2(60, 0), false)
	check(player.action_state == PlayerBase.ActionState.MOVE and player.current_animation_direction == PlayerBase.MoveDirection.RIGHT, "a one-finger swipe moves the player")
	check(cam.mode == PlayerCam.Mode.FOLLOW, "a move brings the camera back")

	# Fingers down while the menu opens are forgotten
	await _open_level(_map(55, 55))
	await _touch(0, left, true)
	await _touch(1, right, true)
	cam.option_panel.display_option_panel()
	await _drag(1, right, right + Vector2(100, 0))
	check(cam.mode == PlayerCam.Mode.FOLLOW, "the camera ignores input under the menu")
	cam.option_panel.hide_panel(false)
	check(player.should_process_input(), "and the player is free again after it")
	await _touch(0, left, false)
	await _touch(1, right, false)
	FriendsSession.link_lost = true
	await _wheel(VIEW_CENTER, MOUSE_BUTTON_WHEEL_DOWN)
	check(cam.mode == PlayerCam.Mode.FOLLOW, "the camera ignores input while the friend is disconnected")
	FriendsSession.link_lost = false


func _test_mouse() -> void:
	await _open_level(_map(55, 55))
	var pointer := Vector2(800, 200)
	await _wheel(pointer, MOUSE_BUTTON_WHEEL_UP)
	check(cam.zoom.x > 1.0 and cam.mode == PlayerCam.Mode.FOLLOW and not cam._follow_button.visible, "the wheel zooms on the player")
	cam._explore(VIEW_CENTER, VIEW_CENTER + Vector2(-300, 300), 0.5)
	var world_point := _to_world(pointer)
	await _wheel(pointer, MOUSE_BUTTON_WHEEL_UP)
	check(cam.mode == PlayerCam.Mode.FREE and _to_world(pointer).distance_to(world_point) < 0.1, "away from the player it zooms on the pointer")
	for step in 30:
		await _wheel(pointer, MOUSE_BUTTON_WHEEL_DOWN)
	check(is_equal_approx(cam.zoom.x, cam.min_zoom()) and cam.global_position.is_equal_approx(cam.map_size / 2.0), "all the way out: the whole map")
	check(not cam._follow_button.visible, "with the whole map in view there is nothing to go back to")
	for step in 30:
		await _wheel(pointer, MOUSE_BUTTON_WHEEL_UP)
	check(is_equal_approx(cam.zoom.x, PlayerCam.MAX_ZOOM), "the zoom in has a limit")

	var before := cam.global_position
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
	motion.position = _to_window(VIEW_CENTER)
	motion.relative = _to_window(VIEW_CENTER) - _to_window(VIEW_CENTER + Vector2(50, 25))
	await _send(motion)
	check(cam.global_position.is_equal_approx(before + Vector2(50, 25) / cam.zoom.x), "a drag with the right button moves the view")
	check(_is_still(), "the mouse camera does not move the player")


func _test_zoom_stays() -> void:
	_close_level()  # It saves its zoom
	Settings._values.camera_zoom = 1.0
	await _open_level(_map(55, 55))
	for step in 4:
		await _wheel(VIEW_CENTER, MOUSE_BUTTON_WHEEL_DOWN)
	var chosen := cam.zoom.x
	check(chosen < 0.6, "zoomed out: %s" % chosen)
	await _key(KEY_D)
	check(player.action_state == PlayerBase.ActionState.MOVE, "the player moves")
	await _settle()
	check(is_equal_approx(cam.zoom.x, chosen) and _on_screen(player.position), "a move does not change the zoom")
	await _open_level(_map(12, 12))
	check(is_equal_approx(cam.zoom.x, cam.min_zoom()) and cam.zoom.x > chosen, "a small map limits it")
	await _open_level(_map(54, 54))
	check(is_equal_approx(cam.zoom.x, chosen), "the next levels open with the chosen zoom: %s" % cam.zoom.x)
	Settings.load_settings()
	check(is_equal_approx(Settings.get_value("camera_zoom"), chosen), "and it is saved")


func _test_camera_button() -> void:
	_close_level()
	Settings._values = Settings.DEFAULTS.duplicate()
	Settings._values.level_intro = false
	await _open_level(_map(55, 55))
	var button := cam.option_panel._camera_button.get_global_rect().get_center()
	await _touch_and_click(button)
	check(cam.option_panel.is_camera_locked() and not player.should_process_input(), "the camera button locks the player")
	var before := cam.global_position
	await _touch(0, VIEW_CENTER, true)
	await _drag(0, VIEW_CENTER, VIEW_CENTER + Vector2(-10, 0))
	check(cam.mode == PlayerCam.Mode.FOLLOW, "a trembling finger does not leave the player")
	for i in 5:
		await _drag(0, VIEW_CENTER + Vector2(-10 - 40 * i, 0), VIEW_CENTER + Vector2(-50 - 40 * i, 0))
	await _touch(0, VIEW_CENTER + Vector2(-210, 0), false)
	check(_is_still() and cam.mode == PlayerCam.Mode.FREE and absf(cam.global_position.x - before.x - 200.0) < 3.0, "one finger drags the view: %s -> %s" % [before, cam.global_position])
	await _touch(0, VIEW_CENTER, true)
	await _touch(0, VIEW_CENTER, false)
	await _touch(0, VIEW_CENTER, true)
	await _touch(0, VIEW_CENTER, false)
	check(not cam.option_panel.is_open(), "quick drags do not open the menu")
	await _key(KEY_D)
	check(_is_still(), "the keys do not move the player")
	check(cam._follow_button.visible, "the button to go back is shown")
	await _touch_and_click(button)
	check(player.should_process_input() and _is_still() and cam.mode == PlayerCam.Mode.FREE, "off again: the player is free, the view stays")
	await _key(KEY_D)
	check(player.action_state == PlayerBase.ActionState.MOVE and cam.mode == PlayerCam.Mode.FOLLOW, "and a move brings the camera back")


func _test_limits() -> void:
	for size in LANDSCAPE:
		tree.root.size = size
		for cells in [Vector2i(10, 10), Vector2i(15, 40), Vector2i(50, 12), Vector2i(55, 55)]:
			await _open_level(_map(cells.x, cells.y), false)
			check(_view_is_inside_map(), "%s, map %s: inside the map around the player" % [size, cells])
			for factor in [0.01, 1.3, 1.3, 1.3, 1.3, 10.0]:
				cam._explore(VIEW_CENTER, VIEW_CENTER, factor)
				for corner in [Vector2(-9999, -9999), Vector2(9999, 9999)]:
					cam._explore(Vector2.ZERO, corner, 1.0)
					check(_view_is_inside_map(), "%s, map %s, zoom %.2f: inside the map" % [size, cells, cam.zoom.x])
					check(_cave_fills_view(), "%s, map %s, zoom %.2f: the cave fills the view around the map" % [size, cells, cam.zoom.x])
	tree.root.size = LANDSCAPE[0]


func _test_online() -> void:
	"""Co-op level: the partner moves during the intro, then the view passes to them when the local player falls"""
	tree.root.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()  # The RPCs run here and find no room
	ClientManager.my_peer_id = 7
	LevelManager.wipe_player_list()
	_close_level()
	MapManager.set_map_grid(_map(55, 54))
	var online: LevelOnline = load(GlobalVariables.level_online_path).instantiate()
	tree.root.add_child(online)
	tree.current_scene = online
	online.spawn_player(online.player_spawn_position, 8)
	var local: PlayerOnline = LevelManager.player_list[0]
	var partner: PlayerOnline = LevelManager.player_list[1]
	check(local.cam.mode == PlayerCam.Mode.INTRO and partner.cam.mode == PlayerCam.Mode.FOLLOW and local.cam.enabled and not partner.cam.enabled, "online: intro on the local camera")
	check(not local.should_process_input(), "online: no input during the intro")
	var start := partner.position
	partner.sync_player_movement(8, Vector2.RIGHT)
	await _frames(10)
	check(partner.position.x > start.x and local.cam.mode == PlayerCam.Mode.INTRO, "online: the partner moves meanwhile")
	cam = local.cam
	player = local
	await _key(KEY_SPACE)
	check(local.should_process_input() and local.cam.option_panel.visible, "online: input back after the skip")

	local.cam._explore(VIEW_CENTER, VIEW_CENTER + Vector2(100, 0), 0.1)
	local.cam.activate()  # What happens when the partner falls
	check(local.cam.mode == PlayerCam.Mode.FREE and local.cam.zoom.x < 1.0, "online: the partner's fall does not disturb the free camera")
	local.handle_on_hole()
	local.on_finale_finished(false)
	check(not local.cam.enabled and partner.cam.enabled, "online: a fallen player watches the partner")
	partner.handle_exit_tile()
	check(partner.finale.is_playing(), "online: the partner climbs the exit")
	partner.finale.reset()
	check(is_equal_approx(partner.cam.zoom.x, partner.cam.min_zoom()), "online: at the same zoom")
	await _wheel(VIEW_CENTER, MOUSE_BUTTON_WHEEL_UP)
	local.cam.option_panel._camera_button.button_pressed = true
	await _touch(0, VIEW_CENTER, true)
	await _drag(0, VIEW_CENTER, VIEW_CENTER + Vector2(100, 0))
	await _touch(0, VIEW_CENTER + Vector2(100, 0), false)
	check(partner.cam.mode == PlayerCam.Mode.FREE and local.cam.mode == PlayerCam.Mode.FOLLOW, "online: and can look around, with one finger too")
	LevelManager.wipe_player_list()
	tree.current_scene = null
	online.free()
	tree.root.multiplayer.multiplayer_peer = null
	ClientManager.my_peer_id = 0


#region HELPERS

func _map(width: int, height: int) -> Array:
	"""Ice in a wall frame, entrance near the bottom left corner, exit near the top right one"""
	var grid := []
	for y in height:
		grid.append("M" + "G".repeat(width - 2) + "M" if y > 0 and y < height - 1 else "M".repeat(width))
	grid[height - 2][1] = "I"
	grid[1][width - 2] = "E"
	return grid


func _open_level(grid: Array, frames := true) -> void:
	_close_level()
	MapManager.set_map_grid(grid)
	var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	LevelManager.player_spawn_position = tilemap.build(MapManager.get_map_grid())
	LevelManager.tilemap = tilemap
	level = load(GlobalVariables.level_offline_path).instantiate()
	tree.root.add_child(level)
	tree.current_scene = level
	GlobalVariables.last_option_panel_close_time = -10.0  # No menu was just closed
	cam = tree.root.get_camera_2d()
	player = cam.get_parent()
	if frames:
		await _frames(2)


func _close_level() -> void:
	if level:
		tree.current_scene = null
		level.free()
		level = null


func _exit() -> Vector2:
	return (Vector2(cam._find_exit()) + Vector2(0.5, 0.5)) * 32.0


func _is_still() -> bool:
	return player.action_state == PlayerBase.ActionState.IDLE and Vector2i(player.current_grid_position) == LevelManager.player_spawn_position


func _to_world(screen: Vector2) -> Vector2:
	return cam.global_position + (screen - cam.get_viewport_rect().size / 2.0) / cam.zoom.x


func _on_screen(world: Vector2) -> bool:
	return Rect2(_to_world(Vector2.ZERO), cam.get_viewport_rect().size / cam.zoom.x).has_point(world)


func _cave_fills_view() -> bool:
	var view := Rect2(_to_world(Vector2.ZERO), cam.get_viewport_rect().size / cam.zoom.x)
	var cave: CaveFloor = LevelManager.tilemap.get_node("CaveFloor")
	return cave.map_size == cam.map_size and cave.covered_rect().encloses(view)


func _view_is_inside_map() -> bool:
	"""On each axis: inside the map, or centred on it when the map is smaller"""
	var view := cam.get_viewport_rect().size / cam.zoom.x
	for axis in 2:
		var from := cam.global_position[axis] - view[axis] / 2.0
		if view[axis] > cam.map_size[axis] + 0.01:
			if not is_equal_approx(cam.global_position[axis], cam.map_size[axis] / 2.0):
				return false
		elif from < -0.01 or from + view[axis] > cam.map_size[axis] + 0.01:
			return false
	return true


func _settle() -> void:
	for frame in 100:
		cam._process(0.05)
	await tree.process_frame


func _frames(count: int) -> void:
	for frame in count:
		await tree.physics_frame
		await tree.process_frame


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	await tree.process_frame
	await tree.process_frame


func _touch(index: int, position: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = _to_window(position)
	event.pressed = pressed
	await _send(event)


func _touch_and_click(position: Vector2) -> void:
	"""A tap on a HUD button, as a phone sends it"""
	await _touch(0, position, true)
	await _touch(0, position, false)


func _drag(index: int, from: Vector2, to: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = _to_window(to)
	event.relative = _to_window(to) - _to_window(from)
	await _send(event)


func _wheel(position: Vector2, button: MouseButton) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = pressed
		event.position = _to_window(position)
		await _send(event)


func _key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		await _send(event)


func _to_window(position: Vector2) -> Vector2:
	return tree.root.get_final_transform() * position


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)

#endregion
