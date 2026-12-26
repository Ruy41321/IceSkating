extends RefCounted
# Every lobby sheet longer than the screen scrolls by dragging a finger on its content and with the mouse
# wheel. Real touch events go through Input, so they become mouse events and reach the controls exactly as
# on a phone. Run through tests/run_tests.gd.

const SHEETS := ["info", "credits", "licenses", "options", "language", "leaderboard", "account", "skin", "friends", "online", "quick"]

var failures := 0
var tree: SceneTree


func run() -> int:
	tree = Engine.get_main_loop()
	var lobby: Control = load(GlobalVariables.start_menu_path).instantiate()
	lobby.preview_status = 1  # ONLINE, no network
	lobby.show_friends = true
	tree.root.add_child(lobby)
	await tree.process_frame
	var scroll: ScrollContainer = lobby._sheet_holder.get_parent()
	for sheet in SHEETS:
		lobby.open_sheet(sheet)
		await tree.create_timer(0.4).timeout  # Slide-in animation
		# Short sheets are made longer than the screen, so every kind of content is dragged
		var filler := Control.new()
		filler.custom_minimum_size.y = 2000
		lobby._sheet_holder.get_child(0).add_child(filler)
		await tree.process_frame
		await tree.process_frame
		for control in _content(lobby._sheet_holder.get_child(0), scroll):
			scroll.scroll_vertical = 0
			await tree.process_frame  # The content moves back on the next layout
			await tree.process_frame
			var center: Vector2 = control.get_global_rect().get_center()
			await _drag(center, center - Vector2(0, 150))
			check(scroll.scroll_vertical > 80, "%s: a drag on %s scrolls (got %d)" % [sheet, control.get_class(), scroll.scroll_vertical])
			check(lobby._sheet_key == sheet, "%s: a drag on %s presses nothing" % [sheet, control.get_class()])
		scroll.scroll_vertical = 0
		await _wheel(scroll.get_global_rect().get_center())
		check(scroll.scroll_vertical > 0, "%s: the mouse wheel scrolls" % sheet)
		filler.free()
		lobby.close_sheet()
	# Options opened a second time: the volume sliders are there, and scrolling does not start on them
	lobby.open_sheet("options")
	await tree.create_timer(0.4).timeout
	scroll.scroll_vertical = 0
	await tree.process_frame
	await tree.process_frame
	var slider: Vector2 = AudioOptionsManager.sfx_slider.get_global_rect().get_center()
	await _drag(slider, slider - Vector2(0, 150))
	check(scroll.scroll_vertical == 0, "a drag on a slider does not scroll")
	scroll.scroll_vertical = 100
	lobby.open_sheet("info")
	check(scroll.scroll_vertical == 0, "a sheet opens at its top")

	lobby.free()
	return failures


func _content(root: Control, scroll: ScrollContainer) -> Array:
	"""One fully visible control of each class in the sheet (sliders keep the drag for themselves)"""
	var found := {}
	for node in root.find_children("*", "Control", true, false):
		if node.is_visible_in_tree() and not node is Slider and not node is Container and node.size.y > 10 \
				and scroll.get_global_rect().has_point(node.get_global_rect().get_center()) and not found.has(node.get_class()):
			found[node.get_class()] = node
	return found.values()


func _drag(from: Vector2, to: Vector2) -> void:
	_touch(from, true)
	await tree.process_frame
	for step in 10:
		var event := InputEventScreenDrag.new()
		event.position = _to_window(from.lerp(to, (step + 1) / 10.0))
		event.relative = _to_window((to - from) / 10.0)
		Input.parse_input_event(event)
		await tree.process_frame
	_touch(to, false)
	await tree.process_frame


func _touch(position: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = _to_window(position)
	event.pressed = pressed
	Input.parse_input_event(event)


func _wheel(position: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_WHEEL_DOWN
		event.factor = 1.0
		event.pressed = pressed
		event.position = _to_window(position)
		Input.parse_input_event(event)
		await tree.process_frame


func _to_window(position: Vector2) -> Vector2:
	return tree.root.get_final_transform() * position


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)
