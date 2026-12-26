extends RefCounted
# Licence texts, from Credits: complete, in the exported builds, opened without a freeze, reached and scrolled with keys
# and gamepad (touch: test_touch_scroll.gd). Run through tests/run_tests.gd.

const MAX_FRAME_MS := 100

var failures := 0
var tree: SceneTree
var lobby: Control


func run() -> int:
	tree = Engine.get_main_loop()
	_test_exports()
	_test_unwrap()
	lobby = load(GlobalVariables.start_menu_path).instantiate()
	lobby.preview_status = 1  # ONLINE, no network
	tree.root.add_child(lobby)
	await tree.process_frame
	await _test_page()
	await _test_keys()
	lobby.free()
	KeyNavigation.active = false
	return failures


func _test_exports() -> void:
	"""Godot exports no .txt file unless a preset asks for it"""
	var presets := ConfigFile.new()
	presets.load("res://export_presets.cfg")
	var clients := 0
	for section in presets.get_sections():
		if section.ends_with(".options") or presets.get_value(section, "dedicated_server"):
			continue
		clients += 1
		var filters: Array = Array(presets.get_value(section, "include_filter").split(",")).map(func(filter): return filter.strip_edges())
		for path in [BasicPanel.EOSG_LICENSE, BasicPanel.EOS_SDK_NOTICES, BasicPanel.FONT_LICENSE]:
			check(filters.any(func(filter): return path.trim_prefix("res://").match(filter)), "%s exports %s" % [presets.get_value(section, "name"), path])
	check(clients == 5, "every client preset is checked: %d" % clients)


func _test_unwrap() -> void:
	var line := "Permission is hereby granted, free of charge, to any person obtaining"
	check(BasicPanel.unwrap(line + "\r\na copy") == line + " a copy", "a sentence broken at the margin is joined")
	for kept in [line + "\n\na copy", line + "\n1. a copy", line + "\nCopyright (c) 2022", "MIT License\nPermission"]:
		check(BasicPanel.unwrap(kept) == kept, "kept: %s" % kept.c_escape())


func _test_page() -> void:
	var panel: BasicPanel = lobby.basic_panel
	lobby.open_sheet("credits")
	await tree.process_frame
	panel.page.find_child("licenses", false, false).pressed.emit()
	check(lobby._sheet_key == "licenses", "Credits open the licences")
	var slowest := 0
	var frames := 0
	while not panel._pending.is_empty() and frames < 300:
		var start := Time.get_ticks_msec()
		await tree.process_frame
		slowest = maxi(slowest, Time.get_ticks_msec() - start)
		frames += 1
	check(panel._pending.is_empty() and slowest < MAX_FRAME_MS, "no freeze: %d frames, the slowest %d ms" % [frames, slowest])
	var text := _squeeze("\n".join(panel.page.get_children().filter(func(node): return node is Label).map(func(label): return label.text)))
	for license in [Engine.get_license_text(), FileAccess.get_file_as_string(BasicPanel.EOSG_LICENSE), FileAccess.get_file_as_string(BasicPanel.EOS_SDK_NOTICES), FileAccess.get_file_as_string(BasicPanel.FONT_LICENSE)] + Engine.get_license_info().values():
		check(license.length() > 300 and text.contains(_squeeze(license)), "complete: %s" % license.left(60).c_escape())
	for component in Engine.get_copyright_info():
		for part in component.parts:
			for copyright in part.copyright:
				check(text.contains(_squeeze(copyright)), "%s: © %s" % [component.name, copyright])
	check(text.contains("Copyright(c)2022DelanoLourenco"), "the copyright line of EOSG")
	check(FileAccess.get_file_as_string(BasicPanel.EOSG_LICENSE).contains("Permission is hereby granted"), "and its MIT text")
	lobby.close_sheet()
	check(lobby._sheet_key == "credits", "Back returns to the credits")
	lobby.open_sheet("licenses")
	lobby.open_sheet("info")  # Left while the page is still being filled
	await tree.process_frame
	await tree.process_frame
	check(panel._pending.is_empty() and not _squeeze(panel.page.get_child(1).text).contains("Permission"), "leaving halfway mixes nothing")
	lobby.close_sheet()


func _test_keys() -> void:
	var scroll: ScrollContainer = lobby._sheet_holder.get_parent()
	KeyNavigation.active = true
	lobby.enter_menu()
	lobby.open_sheet("credits")
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	check(_focused_name() == "licenses", "keys start on the licences link: %s" % _focused_name())
	for expected in ["eula", "privacy"]:
		await _pad(JOY_BUTTON_DPAD_RIGHT)
		check(_focused_name() == expected, "right goes to the next link: %s" % _focused_name())
	for expected in ["eula", "licenses"]:
		await _pad(JOY_BUTTON_DPAD_LEFT)
		check(_focused_name() == expected, "left goes back: %s" % _focused_name())
	await _pad(JOY_BUTTON_A)
	check(lobby._sheet_key == "licenses", "A opens the licences")
	await tree.process_frame
	await tree.process_frame
	check(tree.root.gui_get_focus_owner() == lobby._sheet_back, "with the focus on Back")
	Input.action_press("ui_down")
	for frame in 20:
		await tree.process_frame
	Input.action_release("ui_down")
	check(scroll.scroll_vertical > 0, "down scrolls")
	await _pad(JOY_BUTTON_B)
	check(lobby._sheet_key == "credits", "B returns to the credits")
	await _pad(JOY_BUTTON_B)
	check(lobby._sheet_key == "", "and then to the menu")


#region HELPERS

func _focused_name() -> String:
	var focused := tree.root.gui_get_focus_owner()
	return str(focused.name) if focused else ""


func _pad(button: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		await tree.process_frame
	await tree.process_frame


func _squeeze(text: String) -> String:
	"""Without white space: the page wraps the lines again"""
	return RegEx.create_from_string("\\s+").sub(text, "", true)


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)

#endregion
