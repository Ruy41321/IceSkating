class_name SkinMenu
extends VBoxContainer
# Lobby sheet "Character": the worn one large on the ice with its name, all of them as buttons in a row below, the worn
# one highlighted. Everything shows without scrolling, on phones and with the largest text too.

signal skin_selected(skin: String)

var theme_name := ArtPalette.current_theme()  # The lobby sets its own

var _buttons: Dictionary = {}  # skin -> Button
var _stage := IceStage.new(236, 196)
var _name := Label.new()
var _intro := Label.new()


static func preview(skin: String, style: int = 1, head_only: bool = false) -> AtlasTexture:
	"""The skin's first frame (idle, facing the camera), or just its head for small chips"""
	return crop(skin, style, Rect2(12, 0, 24, 22) if head_only else Rect2(0, 0, PlayerSkins.SIZE, PlayerSkins.SIZE))


static func crop(skin: String, style: int, region: Rect2) -> AtlasTexture:
	"""A part of the skin's first frame, in map pixels (the frame is PlayerSkins.SIZE wide)"""
	var atlas := AtlasTexture.new()
	atlas.atlas = PlayerSkins.texture(skin, style)
	var pixels := float(atlas.atlas.get_height()) / PlayerSkins.SIZE  # Resolution of the sheet
	atlas.region = Rect2(region.position * pixels, region.size * pixels)
	return atlas


func _ready() -> void:
	var worn := HBoxContainer.new()
	worn.add_theme_constant_override("separation", 18)
	add_child(worn)
	_stage.theme_name = theme_name
	worn.add_child(_stage)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	worn.add_child(texts)
	_name.theme_type_variation = "HeadingLabel"
	_intro.theme_type_variation = "MutedLabel"
	for label in [_name, _intro]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		texts.add_child(label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	for skin in PlayerSkins.SKINS:
		var button := Button.new()
		button.icon = crop(skin, 1, IceStage.CHARACTER_REGION)
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size.y = 104
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.texture_filter = PlayerSkins.TEXTURE_FILTER
		button.pressed.connect(_on_pressed.bind(skin))
		row.add_child(button)
		_buttons[skin] = button
	LocalizationManager.language_changed.connect(func(_language): update_texts())
	_show_worn()


func _on_pressed(skin: String) -> void:
	AudioManager.play_ui_sound("select")
	PlayerSkins.select(skin)
	_show_worn()
	skin_selected.emit(skin)


func _show_worn() -> void:
	var worn := PlayerSkins.selected()
	_stage.show_characters([worn], IceStage.Pose.SPIN)
	for skin in _buttons:
		_buttons[skin].theme_type_variation = "PrimaryButton" if skin == worn else ""
	update_texts()


func update_texts() -> void:
	_intro.text = LocalizationManager.get_text("skin_intro")
	_name.text = LocalizationManager.get_text("skin_" + PlayerSkins.selected())
	for skin in _buttons:
		_buttons[skin].tooltip_text = LocalizationManager.get_text("skin_" + skin)
