class_name SettingsPanel
extends VBoxContainer
## Lobby sheet "Options": every player setting, grouped (audio, vibration, graphics, controls,
## accessibility). Volumes are AudioOptionsManager's sliders; the rest are Settings values shown as
## segmented buttons (one row of choices under each label, so long translations still fit).
## Changing a setting that alters the look (theme, text size, contrast, particles) emits look_changed:
## the lobby rebuilds itself to show it.

signal look_changed

const LOOK_KEYS := ["theme", "text_size", "high_contrast", "particles"]
# [group title key, [[setting key, label key, description key or "", [choice label keys]], ...]]
const GROUPS := [
	["settings_vibration", [
		["vibration", "settings_vibration_label", "settings_vibration_desc", ["settings_off", "settings_on"]],
	]],
	["settings_graphics", [
		["particles", "settings_particles", "settings_particles_desc", ["settings_off", "settings_on"]],
		["fps_limit", "settings_fps", "", ["settings_fps_30", "settings_fps_60"]],
		["theme", "settings_theme", "settings_theme_desc", ["settings_theme_auto", "settings_theme_glacier", "settings_theme_midnight"]],
	]],
	["settings_controls", [
		["swipe_sensitivity", "settings_swipe", "settings_swipe_desc", ["settings_low", "settings_normal", "settings_high"]],
		["show_pause_button", "settings_pause_button", "settings_pause_button_desc", ["settings_hide", "settings_show"]],
	]],
	["settings_accessibility", [
		["text_size", "settings_text_size", "", ["settings_small", "settings_normal", "settings_large"]],
		["level_intro", "settings_level_intro", "settings_level_intro_desc", ["settings_off", "settings_on"]],
		["high_contrast", "settings_high_contrast", "settings_high_contrast_desc", ["settings_off", "settings_on"]],
	]],
]

var _texts: Array = []  # [node, localization key]
var _audio := VBoxContainer.new()


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	_heading("settings_audio")
	add_child(_audio)
	for group in GROUPS:
		_heading(group[0])
		for row in group[1]:
			_setting_row(row[0], row[1], row[2], row[3])
	_heading("settings_keyboard")
	_label("settings_keyboard_desc", "MutedLabel")
	LocalizationManager.language_changed.connect(func(_language): update_texts())
	update_texts()


func open() -> void:
	"""Rebuild the volume sliders (they are shared with the in-game menu)"""
	AudioOptionsManager.load_saved_volume_settings()
	AudioOptionsManager.setup_volume_controls()
	AudioOptionsManager.create_options_ui(_audio, false)
	for group in _audio.get_children():  # Full-width rows: long sliders are easier to drag with a finger
		group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for child in group.get_children():
			child.custom_minimum_size.x = 0
			child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if child is HBoxContainer:
				child.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL


func update_texts() -> void:
	for entry in _texts:
		if is_instance_valid(entry[0]):
			entry[0].text = LocalizationManager.get_text(entry[1])
	if is_inside_tree() and _audio.get_child_count() > 0:
		open()  # Slider labels


func _setting_row(key: String, label_key: String, desc_key: String, choice_keys: Array) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	add_child(box)
	box.add_child(_label(label_key, "Label", false))
	if desc_key != "":
		box.add_child(_label(desc_key, "MutedLabel", false))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	var values: Array = Settings.CHOICES.get(key, [false, true])
	var group := ButtonGroup.new()
	for i in values.size():
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.theme_type_variation = "SegmentButton"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = false
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.set_pressed_no_signal(Settings.get_value(key) == values[i])
		button.toggled.connect(func(on: bool): if on: _choose(key, values[i]))
		button.name = "%s_%d" % [key, i]
		_texts.append([button, choice_keys[i]])
		row.add_child(button)


func _choose(key: String, value: Variant) -> void:
	AudioManager.play_ui_sound("select")
	Settings.set_value(key, value)
	if key == "vibration" and value:
		Settings.vibrate("win")  # Feel it once
	if key in LOOK_KEYS:
		look_changed.emit()


func _heading(key: String) -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 4
	add_child(spacer)
	_label(key, "AccentLabel")


func _label(key: String, variation: String, add := true) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_texts.append([label, key])
	if add:
		add_child(label)
	return label
