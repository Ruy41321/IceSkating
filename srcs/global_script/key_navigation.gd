extends Node
## Keyboard and gamepad in the menus (autoload "KeyNavigation"). Knows whether the player is using keys or a pointer
## (mouse, finger), so that a menu opened with a key starts with a focused control and one opened by touch does not.
## Moving the focus is Godot's own (ui_* actions); here only the gamepad's A and B are added to them.

signal pointer_used  # A click or a tap

const NAVIGATION := ["ui_up", "ui_down", "ui_left", "ui_right", "ui_accept"]

const DEAD_ZONE := 0.3  # Worn sticks do not come back to the exact centre

var active := false  # The last input came from the keyboard or a gamepad
var pad := 0  # Gamepad used last


func _ready() -> void:
	for entry in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var event := InputEventJoypadButton.new()
		event.device = -1  # Any gamepad
		event.button_index = entry[1]
		InputMap.action_add_event(entry[0], event)
	get_window().window_input.connect(_on_window_input)  # Before any node sees the event


func _on_window_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		pad = event.device
	if event is InputEventJoypadMotion:
		active = active or absf(event.axis_value) > 0.5
	elif event is InputEventKey or event is InputEventJoypadButton:
		active = active or event.pressed
	elif (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
		active = false
		pointer_used.emit()


func focus_first(root: Node) -> bool:
	"""Focus the first usable control under root"""
	for child in root.get_children():
		if child is Control:
			if not child.visible:
				continue
			if child.focus_mode == Control.FOCUS_ALL and not (child is BaseButton and child.disabled):
				child.grab_focus()
				return true
		if focus_first(child):
			return true
	return false


func start_focus(event: InputEvent, root: Node) -> bool:
	"""A menu opened with the pointer has no focus: the first key gives it one. True if the event was used for that"""
	return get_viewport().gui_get_focus_owner() == null \
		and NAVIGATION.any(func(action): return event.is_action_pressed(action)) and focus_first(root)


func stick(x_axis: JoyAxis, y_axis: JoyAxis) -> Vector2:
	"""Position of a stick: zero in the dead zone, then growing from zero to 1"""
	var value := Vector2(Input.get_joy_axis(pad, x_axis), Input.get_joy_axis(pad, y_axis))
	return value.normalized() * _without_dead_zone(value.length())


func trigger(axis: JoyAxis) -> float:
	return _without_dead_zone(Input.get_joy_axis(pad, axis))


func _without_dead_zone(value: float) -> float:
	return clampf(inverse_lerp(DEAD_ZONE, 1.0, value), 0.0, 1.0)
