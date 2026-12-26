extends RefCounted
# Sharp graphics on large monitors: everything is drawn at the resolution of the window, while layouts and input stay
# in the 648 units tall space they are written for. Phones keep drawing at 648 lines (performance).

const WINDOWS := {Vector2i(1152, 648): 1152.0, Vector2i(1920, 1080): 1152.0, Vector2i(3840, 2160): 1152.0, Vector2i(2340, 1080): 1404.0}

class TouchProbe extends Node:
	var position := Vector2.INF
	func _input(event: InputEvent) -> void:
		if event is InputEventScreenTouch and event.pressed:
			position = event.position

var failures := 0

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func run() -> int:
	var root: Window = Engine.get_main_loop().root
	var size_before := root.size
	check(root.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS, "computers draw at the window's resolution")
	for feature in ["mobile", "web_android", "web_ios"]:
		check(ProjectSettings.get_setting_with_override_and_custom_features("display/window/stretch/mode", [feature]) == "viewport", feature + ": drawn at 648 lines")

	var probe := TouchProbe.new()
	root.add_child(probe)
	for window in WINDOWS:
		root.size = window
		check(root.get_visible_rect().size.is_equal_approx(Vector2(WINDOWS[window], 648)), "%s: the layout is %d x 648" % [window, WINDOWS[window]])
		for pressed in [true, false]:
			var touch := InputEventScreenTouch.new()
			touch.position = Vector2(window) * 0.75  # Pixels of the window
			touch.pressed = pressed
			Input.parse_input_event(touch)
			Input.flush_buffered_events()
		check(probe.position.is_equal_approx(Vector2(WINDOWS[window], 648) * 0.75), "%s: a touch arrives in layout units: %s" % [window, probe.position])
	probe.free()
	root.size = size_before
	return failures
