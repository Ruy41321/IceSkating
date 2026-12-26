class_name PlayerSkins
extends RefCounted
## Player skins (Documentation/10_Art_Style.md, "Player"): 3D models rendered to sprites by
## tools/art/render_characters.py, in two colour styles. The player picks a skin in the lobby and always plays its base
## style (1); when two players in the same match wear the same skin, the one with the higher peer id gets the second (2).

const SKINS := ["kid", "girl", "penguin", "yeti"]
const DEFAULT := "kid"
const TEXTURE := "res://assets/character/rendered/skin_%s_%d.png"  # skin name, style
const TEXTURE_FILTER := CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
const FRAMES := 18  # In one row, see LAYOUT in render_characters.py
const SIZE := 48  # Side of a frame on the map, whatever the resolution of the sheet
const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "player"


static func is_valid(skin: String) -> bool:
	return skin in SKINS


static func known(skin: String) -> String:
	"""The skin itself, or the default one when this version does not have it (a partner with a newer game)"""
	return skin if is_valid(skin) else DEFAULT


static func texture(skin: String, style: int = 1) -> Texture2D:
	return load(TEXTURE % [known(skin), style])


static func dress(sprite: Sprite2D, skin: String, style: int = 1) -> void:
	"""Put a skin on a sprite, SIZE x SIZE on the map"""
	sprite.texture = texture(skin, style)
	sprite.scale = Vector2.ONE * SIZE / sprite.texture.get_height()
	sprite.texture_filter = TEXTURE_FILTER


static func selected() -> String:
	"""Skin chosen in the lobby (saved in user://settings.cfg)"""
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	return known(config.get_value(SETTINGS_SECTION, "skin", DEFAULT))


static func select(skin: String) -> void:
	if not is_valid(skin):
		return
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)  # Keep the other sections
	config.set_value(SETTINGS_SECTION, "skin", skin)
	config.save(SETTINGS_PATH)


static func styles_for(skins: Dictionary) -> Dictionary:
	"""peer id -> skin  =>  peer id -> style. Same skin twice: the higher peer id gets style 2."""
	var styles := {}
	var ids := skins.keys()
	ids.sort()
	var taken: Array = []
	for id in ids:
		styles[id] = 2 if skins[id] in taken else 1
		taken.append(skins[id])
	return styles
