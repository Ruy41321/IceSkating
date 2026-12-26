extends Node
## Localization (autoload "LocalizationManager"). The texts live in one file per language,
## global_script/localization/<code>.gd (const TEXTS), all with the same keys as en.gd
## (tests/test_localization.gd checks keys and %-placeholders). The language picked by the player is
## saved in user://settings.cfg ([localization] language); the first launch uses the device language
## when it is one of ours, Italian otherwise.

signal language_changed(new_language: String)

const DEFAULT_LANGUAGE := "it"
const SETTINGS_PATH := "user://settings.cfg"
## Code -> texts. Codes are what the backend receives as "lang" (emails: it, otherwise English)
const LANGUAGES := {
	"it": preload("res://global_script/localization/it.gd"),
	"en": preload("res://global_script/localization/en.gd"),
	"es": preload("res://global_script/localization/es.gd"),
	"fr": preload("res://global_script/localization/fr.gd"),
	"de": preload("res://global_script/localization/de.gd"),
	"pt_BR": preload("res://global_script/localization/pt_BR.gd"),
}
## Shown in the language list in their own language
const NATIVE_NAMES := {
	"it": "Italiano", "en": "English", "es": "Español", "fr": "Français", "de": "Deutsch", "pt_BR": "Português (Brasil)",
}

var current_language: String = DEFAULT_LANGUAGE


func _ready() -> void:
	load_saved_language()
	GlobalVariables.d_info("Localization Manager initialized with language: " + current_language, "LOCALIZATION")


func get_text(key: String, args: Array = []) -> String:
	"""Text of key in the current language (English, then the key itself, when missing), formatted with args"""
	var texts: Dictionary = LANGUAGES[current_language].TEXTS
	var text: String
	if texts.has(key):
		text = texts[key]
	elif LANGUAGES.en.TEXTS.has(key):
		text = LANGUAGES.en.TEXTS[key]
	else:
		GlobalVariables.d_warning("Translation key not found: " + key, "LOCALIZATION")
		return key
	return text % args if args.size() > 0 else text


func set_language(language_code: String) -> void:
	if not LANGUAGES.has(language_code):
		GlobalVariables.d_error("Unsupported language: " + language_code, "LOCALIZATION")
		return
	current_language = language_code
	save_language_preference()
	language_changed.emit(current_language)
	GlobalVariables.d_info("Language changed to: " + current_language, "LOCALIZATION")


func get_current_language() -> String:
	return current_language


func get_available_languages() -> Array:
	return LANGUAGES.keys()


func get_language_display_name(language_code: String) -> String:
	return NATIVE_NAMES.get(language_code, language_code)


func get_short_code(language_code: String = current_language) -> String:
	"""Two letters for the lobby's language chip: IT, EN, ES, FR, DE, PT"""
	return language_code.left(2).to_upper()


func get_error_message(error_code: String) -> String:
	"""Localized message for an API error code (e.g. "INVALID_CREDENTIALS"), error_unknown if there is none"""
	var key := "error_" + error_code.to_lower()
	return get_text(key) if LANGUAGES.en.TEXTS.has(key) else get_text("error_unknown")


static func language_for_locale(locale: String) -> String:
	"""Our language for a device locale (e.g. "pt_BR", "de_AT", "es"), "" if we do not have it"""
	if locale.begins_with("pt"):
		return "pt_BR"
	var language := locale.left(2)
	return language if LANGUAGES.has(language) else ""


func load_saved_language() -> void:
	var config := ConfigFile.new()
	var saved = config.get_value("localization", "language", "") if config.load(SETTINGS_PATH) == OK else ""
	if LANGUAGES.has(saved):
		current_language = saved
	else:
		var device := language_for_locale(OS.get_locale())
		current_language = device if device != "" else DEFAULT_LANGUAGE


func save_language_preference() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)  # Keep the other sections
	config.set_value("localization", "language", current_language)
	config.save(SETTINGS_PATH)
