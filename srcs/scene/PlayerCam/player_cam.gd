class_name PlayerCam
extends Camera2D
## Level camera, child of its player. It never shows anything outside the map, unless the view is
## larger than the map: then the map is centred.
## - FOLLOW: glides to the player at the zoom the player chose (setting "camera_zoom").
## - INTRO: when a new map opens, starts close on the exit, zooms out over the map and closes in on the player.
##   A tap or a key skips it. The player cannot move meanwhile (blocks_movement).
## - FREE: exploring the map. The button at the bottom, or a move of the player, goes back to FOLLOW.
## Two fingers or the mouse wheel zoom in every mode, and that zoom stays. Two fingers, or the right or middle mouse
## button, drag the view away from the player (FREE). While the HUD's camera button is on (_is_locked) the player
## does not move and one finger, or the left button, is enough. Gamepad: right stick, triggers, R3 to go back;
## Select is that button, for pads without a right stick: the directions move the view, and Select again goes back.

enum Mode { FOLLOW, INTRO, FREE }

const TILE_SIZE := 32.0
const FOLLOW_SPEED := 5.0  # How fast FOLLOW closes the distance (1/s)
const MAX_ZOOM := 2.5  # The minimum shows the whole map (min_zoom)
const WHEEL_ZOOM_STEP := 1.15
const PAN_START := 24.0  # Pixels of drag before the view leaves the player: a pinch is never perfectly still
const OVERVIEW_MARGIN := 0.86  # Room around the whole map, so the HUD does not cover its corners
const PAD_PAN_SPEED := 900.0  # Pixels per second with the stick fully tilted
const PAD_ZOOM_SPEED := 3.0  # Zoom factor in a second with a trigger fully pressed
const EXIT_ZOOM := 2.5
const INTRO_HOLD := 1.0  # Seconds on the exit (the level fades in during the first half)
const INTRO_TRAVEL := 2.8  # Seconds from the exit to the player
const BUTTON_MARGIN := 20

static var _last_intro_map: Array = []  # The intro plays once per map: not when the level is retried

var mode := Mode.FOLLOW
var map_size := Vector2.ZERO  # Pixels
var _intro_time := 0.0
var _exit_position := Vector2.ZERO
var _touches := {}  # Finger index -> position on the screen
var _dragged := Vector2.ZERO  # How far this drag went, until PAN_START
var _chosen_zoom := 1.0
var _is_gesture := false  # From the second finger down until every finger is lifted

@onready var option_panel: OptionPanel = $CanvasLayer/OptionPanel
@onready var _follow_button: Button = $CanvasLayer/FollowButton  # "Tap to skip" in the intro, "Back to the skater" when free


func _ready() -> void:
	top_level = true  # Moves on its own, not with the player
	var grid := MapManager.get_map_grid()
	if not grid.is_empty():
		map_size = Vector2(grid[0].length(), grid.size()) * TILE_SIZE
	_follow_button.theme = option_panel.theme
	_follow_button.pressed.connect(follow_player)
	_chosen_zoom = Settings.get_value("camera_zoom")
	_snap_to_player()


func _exit_tree() -> void:
	_save_zoom()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_forget_touches()  # The release of the fingers may never arrive
		_save_zoom()  # Android may end the app in the background


func _process(delta: float) -> void:
	if mode != Mode.INTRO and _accepts_input():
		_read_directions(delta)
	match mode:
		Mode.FOLLOW:
			var weight := 1.0 - exp(-FOLLOW_SPEED * delta)
			var target := follow_zoom()
			_look_at(global_position.lerp(clamp_to_map(_player_position(), target), weight), lerpf(zoom.x, target, weight))
		Mode.INTRO:
			_intro_time += minf(delta, 0.05)  # The first frame of a level can be very long
			_show_intro_frame(_intro_time)
			if _intro_time >= INTRO_HOLD + INTRO_TRAVEL or option_panel.is_match_over:  # The partner may end the match
				follow_player()
		Mode.FREE:
			_look_at(global_position, zoom.x)  # The window may have been resized
	# When the whole map is in view there is nothing to go back to
	var is_away := global_position.distance_to(clamp_to_map(_player_position(), zoom.x)) > 1.0
	_follow_button.visible = enabled and (mode == Mode.INTRO or mode == Mode.FREE and is_away) and not GlobalVariables.is_option_panel_open


func _input(event: InputEvent) -> void:
	if not _accepts_input():
		_forget_touches()
	elif mode == Mode.INTRO:
		if event is InputEventScreenTouch:
			_track_touch(event)  # A second finger after the skip starts a gesture, not a swipe
		# Mouse clicks also arrive as touches
		if event.is_pressed() and (event is InputEventScreenTouch or event is InputEventKey or event is InputEventJoypadButton):
			follow_player()
			get_viewport().set_input_as_handled()  # The same tap or key must not move the player
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_RIGHT_STICK:
		follow_player()
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK:
		if not LevelManager.option_panel.toggle_camera_lock():
			follow_player()
	elif event is InputEventScreenTouch:
		_track_touch(event)
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_drag_touch(event)
	elif event is InputEventMouseButton and event.pressed:
		_dragged = Vector2.ZERO
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_explore(event.position, event.position, WHEEL_ZOOM_STEP)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_explore(event.position, event.position, 1.0 / WHEEL_ZOOM_STEP)
	elif event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
		_explore(event.position - event.relative, event.position, 1.0)


func activate() -> void:
	"""Take over the view (at the start, and when the partner's player falls in co-op)"""
	if not enabled:
		enabled = true
		_chosen_zoom = Settings.get_value("camera_zoom")  # As the other player's camera had it
		_snap_to_player()


func deactivate() -> void:
	_save_zoom()
	enabled = false
	follow_player()
	_forget_touches()


func set_player_id(player_id: int) -> void:
	"""Online: whose camera (and HUD) this is"""
	option_panel.player_id = player_id


func blocks_movement() -> bool:
	"""The input belongs to the camera: the player must ignore it"""
	return mode == Mode.INTRO or _is_gesture or _is_locked()


func follow_player() -> void:
	"""End the intro or the exploration and glide back to the player"""
	mode = Mode.FOLLOW
	_dragged = Vector2.ZERO
	option_panel.show()


func play_intro() -> void:
	"""Show where the exit is, the first time a map opens (setting "level_intro"). After a reconnection the match
	goes on where it was: no intro."""
	if FriendsSession.link_lost or MapManager.map_grid_backup == _last_intro_map:
		return
	_last_intro_map = MapManager.map_grid_backup
	var exit_cell := _find_exit()
	if exit_cell == Vector2i(-1, -1) or not Settings.get_value("level_intro"):
		return
	_exit_position = (Vector2(exit_cell) + Vector2(0.5, 0.5)) * TILE_SIZE
	_intro_time = 0.0
	mode = Mode.INTRO
	option_panel.hide()
	_set_button_text("camera_skip")
	_show_intro_frame(0.0)


#region VIEW

func follow_zoom() -> float:
	"""The chosen zoom, as far as this map allows it"""
	return clampf(_chosen_zoom, min_zoom(), MAX_ZOOM)

func min_zoom() -> float:
	"""The whole map fits in the view, with a margin; never closer than the normal zoom"""
	if map_size == Vector2.ZERO:
		return 1.0
	var fit := get_viewport_rect().size / map_size
	return minf(1.0, minf(fit.x, fit.y) * OVERVIEW_MARGIN)


func clamp_to_map(center: Vector2, at_zoom: float) -> Vector2:
	"""The closest view centre that shows nothing outside the map"""
	if map_size == Vector2.ZERO:
		return center
	var half_view := get_viewport_rect().size / at_zoom / 2.0
	var margin := half_view.min(map_size / 2.0)  # Map smaller than the view: only its centre is left
	return center.clamp(margin, map_size - margin)


func _look_at(center: Vector2, new_zoom: float) -> void:
	new_zoom = clampf(new_zoom, min_zoom(), MAX_ZOOM)
	zoom = Vector2(new_zoom, new_zoom)
	global_position = clamp_to_map(center, new_zoom)


func _snap_to_player() -> void:
	_look_at(_player_position(), follow_zoom())


func _save_zoom() -> void:
	if enabled:
		Settings.set_value("camera_zoom", _chosen_zoom)


func _player_position() -> Vector2:
	return get_parent().global_position

#endregion


#region INTRO

func _show_intro_frame(time: float) -> void:
	"""Moves from the exit to the player while the zoom goes out to the whole map and back in"""
	var progress := clampf((time - INTRO_HOLD) / INTRO_TRAVEL, 0.0, 1.0)
	var travel := smoothstep(0.2, 0.8, progress)
	var overview := smoothstep(0.0, 0.4, progress) - smoothstep(0.6, 1.0, progress)
	var close_zoom := lerpf(EXIT_ZOOM, follow_zoom(), travel)
	_look_at(_exit_position.lerp(_player_position(), travel), close_zoom * pow(min_zoom() / close_zoom, overview))


func _find_exit() -> Vector2i:
	var grid := MapManager.get_map_grid()
	for y in grid.size():
		var x: int = grid[y].find("E")
		if x != -1:
			return Vector2i(x, y)
	return Vector2i(-1, -1)

#endregion


#region FREE CAMERA

func _accepts_input() -> bool:
	return enabled and not GlobalVariables.is_option_panel_open and not FriendsSession.link_lost


func _read_directions(delta: float) -> void:
	var direction := KeyNavigation.stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
	if _is_locked():
		direction += Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var pan := direction.limit_length() * PAD_PAN_SPEED * delta
	var zooming := KeyNavigation.trigger(JOY_AXIS_TRIGGER_RIGHT) - KeyNavigation.trigger(JOY_AXIS_TRIGGER_LEFT)
	if pan != Vector2.ZERO or zooming != 0.0:
		var center := get_viewport_rect().size / 2.0
		_explore(center, center - pan, pow(PAD_ZOOM_SPEED, zooming * delta))

func _explore(from: Vector2, to: Vector2, zoom_factor: float) -> void:
	"""Zoom by a factor and, once the view has left the player, bring what was at the screen point 'from' to 'to'"""
	var new_zoom := clampf(zoom.x * zoom_factor, min_zoom(), MAX_ZOOM)
	if not is_equal_approx(new_zoom, zoom.x):
		_chosen_zoom = new_zoom
	if mode == Mode.FOLLOW:
		_dragged += to - from
		if _dragged.length() < PAN_START:
			_look_at(global_position, new_zoom)
			return
		mode = Mode.FREE
		_set_button_text("camera_back")
	var screen_center := get_viewport_rect().size / 2.0
	var world_point := global_position + (from - screen_center) / zoom.x
	_look_at(world_point - (to - screen_center) / new_zoom, new_zoom)


func _is_locked() -> bool:
	"""The HUD's camera button is on. It is on the local player's panel, also while watching the partner's camera"""
	return is_instance_valid(LevelManager.option_panel) and LevelManager.option_panel.is_camera_locked()


func _track_touch(event: InputEventScreenTouch) -> void:
	_dragged = Vector2.ZERO
	if event.pressed:
		_touches[event.index] = event.position
		_is_gesture = _is_gesture or _touches.size() > 1
	else:
		_touches.erase(event.index)
		_is_gesture = _is_gesture and not _touches.is_empty()


func _drag_touch(event: InputEventScreenDrag) -> void:
	var before: Array = _touches.values()
	_touches[event.index] = event.position
	var after: Array = _touches.values()
	if after.size() == 2:
		var spread: float = maxf(before[0].distance_to(before[1]), 1.0)
		_explore((before[0] + before[1]) / 2.0, (after[0] + after[1]) / 2.0, maxf(after[0].distance_to(after[1]), 1.0) / spread)
	elif after.size() == 1 and _is_locked():
		_explore(before[0], after[0], 1.0)


func _forget_touches() -> void:
	_touches.clear()
	_is_gesture = false


func _set_button_text(key: String) -> void:
	_follow_button.text = LocalizationManager.get_text(key)
	_follow_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, BUTTON_MARGIN)

#endregion
