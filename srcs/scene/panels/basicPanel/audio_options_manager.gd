class_name AudioOptionsManager
extends RefCounted

"""
Volume options, used by the lobby (SettingsPanel) and the in-game menu (OptionPanel):
creates the sliders, shows them and saves their values.
"""

#region CONSTANTS

const CONFIG_FILE_PATH = "user://settings.cfg"
const AUDIO_SETTINGS_SECTION = "audio_settings"

#endregion

#region VOLUME SLIDERS

static var master_slider: HSlider
static var sfx_slider: HSlider
static var ui_slider: HSlider
static var music_slider: HSlider

#endregion

#region INITIALIZATION

static func setup_volume_controls() -> void:
	"""Create the volume controls"""
	# Create the sliders only if they do not exist yet
	if not master_slider:
		master_slider = _create_volume_slider(AudioManager.master_volume)
		master_slider.value_changed.connect(_on_master_volume_changed)
	
	if not sfx_slider:
		sfx_slider = _create_volume_slider(AudioManager.sfx_volume)
		sfx_slider.value_changed.connect(_on_sfx_volume_changed)
	
	if not ui_slider:
		ui_slider = _create_volume_slider(AudioManager.ui_volume)
		ui_slider.value_changed.connect(_on_ui_volume_changed)
	
	if not music_slider:
		music_slider = _create_volume_slider(AudioManager.music_volume)
		music_slider.value_changed.connect(_on_music_volume_changed)

static func _create_volume_slider(initial_value: float) -> HSlider:
	"""Create one volume slider"""
	var slider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05  # One key press
	slider.value = initial_value
	slider.custom_minimum_size = Vector2(300, 30)
	
	slider.mouse_filter = Control.MOUSE_FILTER_STOP  # Dragging it never scrolls the sheet (TouchScroll)
	slider.focus_mode = Control.FOCUS_ALL
	slider.editable = true
	
	return slider

static func recreate_sliders_if_needed() -> void:
	"""Create the sliders again if they were freed when the language changed"""
	# Are the sliders still valid?
	if not is_instance_valid(master_slider):
		master_slider = _create_volume_slider(AudioManager.master_volume)
		# Connect only once
		if not master_slider.value_changed.is_connected(_on_master_volume_changed):
			master_slider.value_changed.connect(_on_master_volume_changed)
	
	if not is_instance_valid(sfx_slider):
		sfx_slider = _create_volume_slider(AudioManager.sfx_volume)
		if not sfx_slider.value_changed.is_connected(_on_sfx_volume_changed):
			sfx_slider.value_changed.connect(_on_sfx_volume_changed)
	
	if not is_instance_valid(ui_slider):
		ui_slider = _create_volume_slider(AudioManager.ui_volume)
		if not ui_slider.value_changed.is_connected(_on_ui_volume_changed):
			ui_slider.value_changed.connect(_on_ui_volume_changed)
	
	if not is_instance_valid(music_slider):
		music_slider = _create_volume_slider(AudioManager.music_volume)
		if not music_slider.value_changed.is_connected(_on_music_volume_changed):
			music_slider.value_changed.connect(_on_music_volume_changed)

#endregion

#region UI CREATION

static func create_options_ui(parent_container: VBoxContainer, with_title: bool = true) -> void:
	"""Build the volume options with their sliders"""
	# Drop the old controls, sliders included (reopened, or the language changed). At once: the container
	# may be outside the tree, where there is no next frame to wait for
	for child in parent_container.get_children():
		child.free()
	
	recreate_sliders_if_needed()
	
	# Title (the lobby sheet has its own)
	if with_title:
		_add_title(parent_container)

	# Master Volume
	parent_container.add_child(_create_volume_control_group("options_master_volume", master_slider))
	parent_container.add_child(_create_spacer(5))
	
	# SFX Volume
	parent_container.add_child(_create_volume_control_group("options_sfx_volume", sfx_slider))
	parent_container.add_child(_create_spacer(5))
	
	# UI Volume
	parent_container.add_child(_create_volume_control_group("options_ui_volume", ui_slider))
	parent_container.add_child(_create_spacer(5))
	
	# Music Volume
	parent_container.add_child(_create_volume_control_group("options_music_volume", music_slider))
	parent_container.add_child(_create_spacer(10))

static func _add_title(parent_container: VBoxContainer) -> void:
	var title_label = RichTextLabel.new()
	title_label.text = "[center][b]" + LocalizationManager.get_text("options_title") + "[/b][/center]"
	title_label.fit_content = true
	title_label.custom_minimum_size = Vector2(400, 40)
	title_label.bbcode_enabled = true
	parent_container.add_child(title_label)
	
	# Spacing
	parent_container.add_child(_create_spacer(10))

static func _create_volume_control_group(label_key: String, slider: HSlider) -> VBoxContainer:
	"""Create a volume control: label and slider"""
	var group = VBoxContainer.new()
	group.set_h_size_flags(Control.SIZE_SHRINK_CENTER)
	
	# Label
	var label = RichTextLabel.new()
	label.text = "[b]" + LocalizationManager.get_text(label_key) + "[/b]"
	label.fit_content = true
	label.custom_minimum_size = Vector2(300, 25)
	label.bbcode_enabled = true
	group.add_child(label)
	
	# Slider and value side by side
	var h_container = HBoxContainer.new()
	
	# Slider
	h_container.add_child(slider)
	
	# Value label
	var value_label = Label.new()
	value_label.text = str(int(slider.value * 100)) + "%"
	value_label.custom_minimum_size = Vector2(50, 30)
	h_container.add_child(value_label)
	
	# Disconnect the value display of a previous UI, or its callbacks would pile up
	var connections = slider.value_changed.get_connections()
	for connection in connections:
		# Only the ones of the value display: those that change the volume are _on_*_volume_changed
		var callable_object = connection.callable.get_object()
		if callable_object == null:  # Anonymous callback (lambda)
			slider.value_changed.disconnect(connection.callable)
	
	# Keep the label up to date
	slider.value_changed.connect(func(value): value_label.text = str(int(value * 100)) + "%")
	
	group.add_child(h_container)
	return group

static func _create_spacer(height: int) -> Control:
	"""Create a vertical spacer"""
	var spacer = Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	return spacer

static func update_slider_values() -> void:
	"""Set the sliders to the current volumes"""
	# The sliders may not exist
	if master_slider and is_instance_valid(master_slider):
		master_slider.value = AudioManager.master_volume
	if sfx_slider and is_instance_valid(sfx_slider):
		sfx_slider.value = AudioManager.sfx_volume
	if ui_slider and is_instance_valid(ui_slider):
		ui_slider.value = AudioManager.ui_volume
	if music_slider and is_instance_valid(music_slider):
		music_slider.value = AudioManager.music_volume

#endregion

#region SETTINGS PERSISTENCE

static func load_saved_volume_settings() -> void:
	"""Load the saved volumes from the settings file"""
	var config = ConfigFile.new()
	var err = config.load(CONFIG_FILE_PATH)
	
	if err == OK:
		# Saved values, or the defaults
		var master_vol = config.get_value(AUDIO_SETTINGS_SECTION, "master_volume", AudioManager.master_volume)
		var sfx_vol = config.get_value(AUDIO_SETTINGS_SECTION, "sfx_volume", AudioManager.sfx_volume)
		var ui_vol = config.get_value(AUDIO_SETTINGS_SECTION, "ui_volume", AudioManager.ui_volume)
		var music_vol = config.get_value(AUDIO_SETTINGS_SECTION, "music_volume", AudioManager.music_volume)
		
		# Apply them to the AudioManager
		AudioManager.set_master_volume(master_vol)
		AudioManager.set_sfx_volume(sfx_vol)
		AudioManager.set_ui_volume(ui_vol)
		AudioManager.set_music_volume(music_vol)
		
		# Update the sliders if they exist
		update_slider_values()
		
		GlobalVariables.d_info("Volume settings loaded from config", "AUDIO")
	else:
		GlobalVariables.d_info("No volume settings found, using defaults", "AUDIO")

static func save_volume_settings() -> void:
	"""Save the current volumes in the settings file"""
	var config = ConfigFile.new()
	var err = config.load(CONFIG_FILE_PATH)  # Keep the settings already there
	
	# No file yet: start from an empty one
	if err != OK:
		GlobalVariables.d_info("Could not load existing config, creating new one", "AUDIO")
	
	# Current volumes in the audio_settings section
	config.set_value(AUDIO_SETTINGS_SECTION, "master_volume", AudioManager.master_volume)
	config.set_value(AUDIO_SETTINGS_SECTION, "sfx_volume", AudioManager.sfx_volume)
	config.set_value(AUDIO_SETTINGS_SECTION, "ui_volume", AudioManager.ui_volume)
	config.set_value(AUDIO_SETTINGS_SECTION, "music_volume", AudioManager.music_volume)
	
	# The other sections stay as they are
	var save_err = config.save(CONFIG_FILE_PATH)
	if save_err == OK:
		GlobalVariables.d_verbose("Volume settings saved to config", "AUDIO")
	else:
		GlobalVariables.d_error("Failed to save volume settings: " + str(save_err), "AUDIO")

#endregion

#region VOLUME CONTROL CALLBACKS

static func _on_master_volume_changed(value: float) -> void:
	"""Master volume changed"""
	AudioManager.set_master_volume(value)
	save_volume_settings()

static func _on_sfx_volume_changed(value: float) -> void:
	"""Effects volume changed"""
	AudioManager.set_sfx_volume(value)
	AudioManager.play_sound("wall_stop")  # Test sound (no vibration)
	save_volume_settings()

static func _on_ui_volume_changed(value: float) -> void:
	"""Interface volume changed"""
	AudioManager.set_ui_volume(value)
	AudioManager.play_ui_sound("click")  # Test UI sound
	save_volume_settings()

static func _on_music_volume_changed(value: float) -> void:
	"""Music volume changed"""
	AudioManager.set_music_volume(value)
	save_volume_settings()

#endregion
