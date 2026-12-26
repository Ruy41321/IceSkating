class_name LanguagePanel
extends VBoxContainer
# Lobby sheet "Language": one button per available language, the current one highlighted.

signal language_selected

var language_buttons: Dictionary = {}  # language code -> Button

func _ready() -> void:
	for lang_code in LocalizationManager.get_available_languages():
		var button = Button.new()
		button.pressed.connect(_on_language_button_pressed.bind(lang_code))
		add_child(button)
		language_buttons[lang_code] = button
	LocalizationManager.language_changed.connect(func(_language): update_texts())
	update_texts()

func _on_language_button_pressed(language_code: String) -> void:
	LocalizationManager.set_language(language_code)
	language_selected.emit()

func update_texts() -> void:
	var current = LocalizationManager.get_current_language()
	for lang_code in language_buttons:
		var button: Button = language_buttons[lang_code]
		button.text = LocalizationManager.get_language_display_name(lang_code)
		button.theme_type_variation = "PrimaryButton" if lang_code == current else ""
