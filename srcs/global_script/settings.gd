extends Node
## Player settings (autoload "Settings"), saved in user://settings.cfg, section [settings]. Volumes keep
## their own section (AudioOptionsManager), language too (LocalizationManager). Read a value with
## Settings.get_value(key), change it with Settings.set_value(key, value): it is saved and applied at once.
## The lobby's Options sheet (SettingsPanel) shows every value but the camera zoom; see Documentation/07_Support_Systems.md.

signal changed(key: String)

const SECTION := "settings"
const DEFAULTS := {
	"vibration": true,  # Android haptics on bump, ice break and win
	"particles": true,  # Falling snow, ice spray, ice shards
	"fps_limit": 60,  # 30 or 60
	"theme": "auto",  # "auto" (time of day), "glacier" or "midnight"
	"swipe_sensitivity": 1,  # Index into SWIPE_DISTANCES: low, normal, high
	"show_pause_button": true,  # On-screen pause button (Esc and double tap always work)
	"text_size": 1,  # Index into TEXT_SCALES: small, normal, large
	"level_intro": true,  # The camera shows the exit when a new map opens
	"camera_zoom": 1.0,  # Chosen in the level with the wheel or two fingers (PlayerCam), not in the Options sheet
	"high_contrast": false,  # Shapes and strong colours on special tiles (colour-blind friendly)
}
const CHOICES := {  # Allowed values of the multiple-choice settings, in display order
	"fps_limit": [30, 60],
	"theme": ["auto", "glacier", "midnight"],
	"swipe_sensitivity": [0, 1, 2],
	"text_size": [0, 1, 2],
}
const SWIPE_DISTANCES := [80.0, 50.0, 30.0]  # Pixels a finger must travel for a swipe
const TEXT_SCALES := [0.85, 1.0, 1.15]
const VIBRATION_MS := {"bump": 25, "ice_break": 40, "win": 120}

var path := "user://settings.cfg"  # var so tests do not touch the real settings
var _values := DEFAULTS.duplicate()


func _ready() -> void:
	load_settings()
	apply()


func load_settings() -> void:
	var config := ConfigFile.new()
	config.load(path)  # A missing file just means the defaults
	for key in DEFAULTS:
		_values[key] = _sanitize(key, config.get_value(SECTION, key, DEFAULTS[key]))


func get_value(key: String) -> Variant:
	return _values[key]


func set_value(key: String, value: Variant) -> void:
	value = _sanitize(key, value)
	if _values[key] == value:
		return
	_values[key] = value
	var config := ConfigFile.new()
	config.load(path)  # Keep the other sections
	config.set_value(SECTION, key, value)
	if config.save(path) != OK:
		GlobalVariables.d_error("Failed to save the settings", "GENERAL")
	apply()
	changed.emit(key)


func apply() -> void:
	"""Engine-level settings; the others are read where they are used"""
	if not "--server" in OS.get_cmdline_args():  # The dedicated server sets its own frame cap
		Engine.max_fps = _values.fps_limit


func _sanitize(key: String, value: Variant) -> Variant:
	"""Wrong types or values (old or hand-edited file) fall back to the default"""
	var default: Variant = DEFAULTS[key]
	if typeof(value) != typeof(default) or (CHOICES.has(key) and not value in CHOICES[key]):
		return default
	return value


#region HELPERS READ BY THE GAME

func swipe_distance() -> float:
	return SWIPE_DISTANCES[_values.swipe_sensitivity]


func text_scale() -> float:
	return TEXT_SCALES[_values.text_size]


func font_size(base: int) -> int:
	"""A font size scaled by the text size setting"""
	return roundi(base * text_scale())


func particles_enabled() -> bool:
	return _values.particles


func theme_choice() -> String:
	"""'' = follow the clock, otherwise the theme picked by the player"""
	return "" if _values.theme == "auto" else _values.theme


func vibrate(kind: String) -> void:
	"""Short haptic pulse on phones (bump, ice_break, win) when vibration is on"""
	if _values.vibration and OS.has_feature("mobile"):
		Input.vibrate_handheld(VIBRATION_MS[kind])

#endregion
