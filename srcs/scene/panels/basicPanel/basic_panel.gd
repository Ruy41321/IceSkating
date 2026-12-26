class_name BasicPanel
extends VBoxContainer
# Lobby sheet content for the text pages: how to play (info), credits and the licence texts (licenses). The lobby
# shows the sheet and its title; this node fills the body.

signal licenses_pressed

# Not required by the CC0 licence, but deserved (assets/audio/SOURCES.md)
const RECORDISTS := ["splodge123", "Nox_Sound", "humanoide9000", "timbreknight", "Euphrosyyn", "jakubp.jp", "bruno.auzet", "Sclolex"]

# Every client preset exports these with its include_filter: Godot leaves .txt files out by default
const EOSG_LICENSE := "res://licenses/eosg.txt"  # Copy of the addon's LICENSE.md, which is gitignored
const EOS_SDK_NOTICES := "res://licenses/eos_sdk.txt"  # ThirdPartyNotices of Epic's SDK zip, in UTF-8
const FONT_LICENSE := "res://art/fonts/Fredoka/OFL.txt"
const CHARACTERS_PER_LABEL := 1500
const CHARACTERS_PER_FRAME := 1500  # Laying out all the licences at once would freeze the game for a moment

var theme_name := ArtPalette.current_theme()  # The lobby sets its own
var page := VBoxContainer.new()  # Section headings and entries
var _shown := ""  # "credits", "info", "licenses"
var _pending: Array[Label] = []  # Of the licences: added to the page a few per frame


func _init() -> void:
	page.add_theme_constant_override("separation", 14)
	add_child(page)


func _ready() -> void:
	LocalizationManager.language_changed.connect(_on_language_changed)


func _process(_delta: float) -> void:
	var characters := 0
	while not _pending.is_empty() and characters < CHARACTERS_PER_FRAME:
		var label: Label = _pending.pop_front()
		characters += label.text.length()
		page.add_child(label)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_drop_pending()


func _on_language_changed(_new_language: String) -> void:
	match _shown:
		"credits": show_credits()
		"info": show_info()
		"licenses": show_licenses()


func _start_page(name: String) -> void:
	_shown = name
	_drop_pending()
	for child in page.get_children():
		page.remove_child(child)
		child.queue_free()


func _drop_pending() -> void:
	for label in _pending:
		label.free()
	_pending.clear()


func _t(key: String) -> String:
	return LocalizationManager.get_text(key)


func _section(title_key: String) -> void:
	if page.get_child_count() > 0:
		var space := Control.new()
		space.custom_minimum_size.y = 12
		page.add_child(space)
	page.add_child(_label(_t(title_key), "SectionLabel"))


func _entry(title: String, text: String, tile := "") -> void:
	"""A name with its text below and, for the tiles of the rink, their picture"""
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	page.add_child(row)
	if tile != "":
		row.add_child(LobbyStyle.tile_icon(theme_name, GlobalVariables.tile_mapping[tile], 48))
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 2)
	row.add_child(column)
	column.add_child(_label(title, "EntryLabel"))
	column.add_child(_label(text, "BodyLabel"))


func _label(text: String, variation: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _link(link_name: String, text_key: String, on_pressed: Callable) -> LinkButton:
	var link := LinkButton.new()
	link.name = link_name
	link.text = _t(text_key)
	link.focus_mode = Control.FOCUS_ALL
	link.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	link.pressed.connect(on_pressed)
	page.add_child(link)
	return link


func show_info() -> void:
	_start_page("info")
	_section("info_goal")
	page.add_child(_label(_t("info_goal_text"), "BodyLabel"))
	_section("info_tiles")
	for tile in [["ice", "G"], ["snow", "T"], ["fragile", "D"], ["hole", "B"], ["belt", "1"], ["exit", "E"]]:
		_entry(_t("info_tile_" + tile[0]), _t("info_tile_%s_text" % tile[0]), tile[1])
	_section("info_controls")
	_entry(_t("info_phone"), _t("info_phone_text"))
	_entry(_t("info_computer"), _t("info_computer_text"))
	_entry(_t("info_gamepad"), _t("info_gamepad_text"))
	_entry(_t("info_camera"), _t("info_camera_text"))
	_section("info_modes")
	_entry(_t("lobby_quick_play"), _t("info_mode_quick"))
	_entry(_t("game_play_with_friend"), _t("info_mode_friends"))
	_entry(_t("game_career"), _t("info_mode_career"))
	_entry(_t("game_ranked"), _t("info_mode_ranked"))


func show_credits() -> void:
	_start_page("credits")
	_section("credits_game_by")
	_entry("Luigi Pennisi", _t("credits_programming"))
	_section("credits_ai")
	_entry("Claude", _t("credits_ai_text"))
	_entry("Gemini", _t("credits_gemini_text"))
	_section("credits_audio")
	_entry("CC0 1.0", LocalizationManager.get_text("credits_audio_text", [", ".join(RECORDISTS)]))
	_section("credits_third_party")
	for component in [
		["Godot Engine", "credits_engine", "MIT", "© Juan Linietsky, Ariel Manzur, Godot Engine contributors"],
		["Epic Online Services", "credits_eos", "MIT (EOSG)", "© Delano Lourenco"],
		["Fredoka", "credits_font", "SIL Open Font License 1.1", "© The Fredoka Project Authors"],
	]:
		_entry(component[0], "%s\n%s\n%s" % [_t(component[1]), LocalizationManager.get_text("credits_license", [component[2]]), component[3]])
	var link := _link("licenses", "credits_licenses", licenses_pressed.emit)
	_section("legal_title")
	for document in ["eula", "privacy"]:
		var next := _link(document, "legal_" + document, GameAPI.open_legal_page.bind(document))
		link.focus_neighbor_right = link.get_path_to(next)  # Up and down scroll: left and right change link
		next.focus_neighbor_left = next.get_path_to(link)
		link = next
	_section("credits_thanks_title")
	_entry("Giuseppe Vigilante", _t("credits_thanks_prototype"))
	var goodbye := _label(_t("credits_thanks"), "EntryLabel")
	goodbye.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(goodbye)


func show_licenses() -> void:
	"""The full texts, in English as their authors wrote them: the game's own components first, then what Godot and the EOS SDK contain"""
	_start_page("licenses")
	_add_later("Godot Engine", "SectionLabel")
	_add_license_text(Engine.get_license_text())
	_add_later("EOSG (Epic Online Services for Godot)", "SectionLabel")
	_add_license_text(FileAccess.get_file_as_string(EOSG_LICENSE))
	_add_later("Fredoka", "SectionLabel")
	_add_license_text(FileAccess.get_file_as_string(FONT_LICENSE))
	_add_later(_t("licenses_components"), "SectionLabel")
	for component in Engine.get_copyright_info():
		_add_later(component.name, "EntryLabel")
		for part in component.parts:
			_add_later("© %s\nLicence: %s" % ["\n© ".join(part.copyright), part.license], "BodyLabel")
	_add_later(_t("licenses_texts"), "SectionLabel")
	var texts := Engine.get_license_info()
	for license in texts:
		_add_later(license, "EntryLabel")
		_add_license_text(texts[license])
	_add_later("Epic Online Services SDK: third-party software notices", "SectionLabel")
	_add_license_text(FileAccess.get_file_as_string(EOS_SDK_NOTICES))


func _add_later(text: String, variation: String) -> void:
	_pending.append(_label(text, variation))


func _add_license_text(text: String) -> void:
	"""In labels of a few paragraphs each: only those on the screen are drawn"""
	var block := ""
	for paragraph in unwrap(text).split("\n\n", false):
		if block.length() + paragraph.length() > CHARACTERS_PER_LABEL and block != "":
			_add_later(block, "BodyLabel")
			block = ""
		block += ("\n\n" if block != "" else "") + paragraph
	_add_later(block, "BodyLabel")


static func unwrap(text: String) -> String:
	"""Join the lines that were broken at about 75 columns, wider than the sheet. Lists, titles and copyright lines stay"""
	text = RegEx.create_from_string("[ \\t\\r]+(?=\\n)").sub(text, "", true).strip_edges()
	return RegEx.create_from_string("(?<=[^\\n]{50})\\n[ \\t]*(?=[A-Za-z\"'`])(?!Copyright)").sub(text, " ", true)
