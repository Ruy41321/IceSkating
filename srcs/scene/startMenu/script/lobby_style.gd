class_name LobbyStyle
extends RefCounted
## Look of the lobby: colours derived from the ArtPalette theme (glacier by day, midnight by night) and the
## Theme of every lobby control, built from them (see Documentation/07_Support_Systems.md, "Lobby").
## Sizes are for the landscape viewport (648 px tall) and stay big enough for a finger on a phone; font
## sizes follow the text size setting (Settings.font_size). The font itself comes from the project-wide
## Theme (art/theme/ui_theme.tres, project setting gui/theme/custom): only the weights are picked here.

const WEIGHT_REGULAR := 500
const WEIGHT_BOLD := 650
const TEXT := Color("f4fbff")
const ONLINE := Color("5fd68a")
const OFFLINE := Color("ff7a6b")
const RADIUS := 14


static func colors(theme_name: String) -> Dictionary:
	var p := ArtPalette.get_palette(theme_name)
	return {
		"background": p.background,
		"glass": Color(p.background, 0.72),
		"raised": p.background.lerp(p.ice, 0.35),
		"border": Color(p.ice_light, 0.35),
		"accent": p.accent,
		"ice": p.ice,
		"ice_light": p.ice_light,
		"spawn": p.spawn,
		"text": TEXT,
		"muted": Color(TEXT, 0.7),
		"online": ONLINE,
		"offline": OFFLINE,
		"checking": p.ice_light,
	}


static func box(color: Color, radius: float, pad_x: float, pad_y: float, border: Color = Color.TRANSPARENT, border_width: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(radius))
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	style.border_color = border
	style.set_border_width_all(border_width)
	style.anti_aliasing = true
	return style


static func make_theme(c: Dictionary) -> Theme:
	var t := Theme.new()
	t.default_font_size = Settings.font_size(24)

	_button(t, "Button", c.raised, c.text, 20, 13, c.accent)
	_button(t, "PrimaryButton", c.accent, c.background, 20, 13, c.text)
	_button(t, "FlatButton", Color.TRANSPARENT, c.muted, 12, 8, c.accent)
	_button(t, "ChipButton", c.glass, c.text, 16, 8, c.accent, c.border)
	for type in ["FlatButton", "ChipButton"]:
		t.set_font_size("font_size", type, Settings.font_size(20))
	t.set_color("font_hover_color", "FlatButton", c.accent)
	t.set_color("font_focus_color", "FlatButton", c.accent)
	t.set_constant("icon_max_width", "ChipButton", 22)

	# Segmented choices (settings, leaderboard tabs): the selected one is filled with the accent colour
	_button(t, "SegmentButton", Color(c.background, 0.55), c.text, 10, 10, c.accent, c.border)
	t.set_font_size("font_size", "SegmentButton", Settings.font_size(19))
	t.set_stylebox("focus", "SegmentButton", box(Color.TRANSPARENT, RADIUS, 10, 10, c.text, 3))  # Visible on the accent too
	for state in ["pressed", "hover_pressed"]:
		t.set_stylebox(state, "SegmentButton", box(c.accent, RADIUS, 10, 10, c.accent, 1))
	for state in ["font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(state, "SegmentButton", c.background)

	# Main menu entries: a slab of ice that lights up with an accent edge when hovered or selected
	t.set_type_variation("MenuSlab", "Button")
	var slab := box(Color(c.background, 0.45), RADIUS, 18, 12, c.border, 1)
	var lit := box(Color(c.background, 0.88), RADIUS, 18, 12, c.accent, 0)
	lit.border_width_left = 6
	lit.shadow_color = Color(c.accent, 0.25)
	lit.shadow_size = 10
	for state in ["normal", "disabled"]:
		t.set_stylebox(state, "MenuSlab", slab)
	for state in ["hover", "pressed", "focus", "hover_pressed"]:
		t.set_stylebox(state, "MenuSlab", lit)

	t.set_stylebox("focus", "ScrollContainer", box(Color.TRANSPARENT, RADIUS, 0, 0, c.accent, 2))
	t.set_color("font_color", "Label", c.text)
	t.set_color("default_color", "RichTextLabel", c.text)
	t.set_font_size("normal_font_size", "RichTextLabel", Settings.font_size(22))
	t.set_font_size("bold_font_size", "RichTextLabel", Settings.font_size(22))
	t.set_font("bold_font", "RichTextLabel", font(WEIGHT_BOLD))
	for type in ["Button", "PrimaryButton", "ChipButton", "SegmentButton"]:
		t.set_font("font", type, font(WEIGHT_BOLD))
	_label(t, "HeadingLabel", 30, c.text, WEIGHT_BOLD)
	_label(t, "SlabLabel", 28, c.text, WEIGHT_BOLD)
	_label(t, "AccentLabel", 18, c.accent, WEIGHT_BOLD)
	_label(t, "MutedLabel", 19, c.muted)
	# Text pages (How to play, Credits): section heading, entry name, body
	_label(t, "SectionLabel", 25, c.accent, WEIGHT_BOLD)
	_label(t, "EntryLabel", 22, c.text, WEIGHT_BOLD)
	_label(t, "BodyLabel", 21, Color(c.text, 0.88))
	t.set_constant("line_spacing", "BodyLabel", 4)
	_label(t, "CodeLabel", 72, c.accent, WEIGHT_BOLD)
	t.set_stylebox("normal", "ToastLabel", box(Color(c.background, 0.95), RADIUS, 20, 10, c.accent, 2))
	_label(t, "ToastLabel", 20, c.text)

	var glass := box(c.glass, 22, 26, 22, c.border, 1)
	glass.shadow_color = Color(0, 0, 0, 0.35)
	glass.shadow_size = 18
	t.set_stylebox("panel", "PanelContainer", glass)
	t.set_stylebox("panel", "BannerPanel", box(Color(c.offline, 0.18), RADIUS, 16, 10, Color(c.offline, 0.7), 1))
	t.set_type_variation("BannerPanel", "PanelContainer")

	t.set_stylebox("normal", "LineEdit", box(Color(c.background, 0.8), RADIUS, 18, 12, c.border, 1))
	t.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, RADIUS, 18, 12, c.accent, 2))
	t.set_color("font_color", "LineEdit", c.text)
	t.set_color("font_placeholder_color", "LineEdit", c.muted)
	t.set_color("caret_color", "LineEdit", c.accent)

	t.set_stylebox("slider", "HSlider", box(Color(c.background, 0.8), 6, 0, 5, c.border, 1))
	t.set_stylebox("grabber_area", "HSlider", box(c.accent, 6, 0, 5))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(c.accent, 6, 0, 5))
	t.set_icon("grabber", "HSlider", dot_texture(32, c.text))
	t.set_icon("grabber_highlight", "HSlider", dot_texture(42, c.text))  # Also when focused
	t.set_color("font_color", "LinkButton", c.ice_light)
	t.set_font_size("font_size", "LinkButton", Settings.font_size(18))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(state, "CheckBox", c.text)
	t.set_font_size("font_size", "CheckBox", Settings.font_size(18))
	t.set_font("font", "CheckBox", font(WEIGHT_REGULAR))
	t.set_constant("h_separation", "CheckBox", 12)
	t.set_stylebox("focus", "CheckBox", box(Color.TRANSPARENT, RADIUS, 6, 6, c.accent, 2))
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		t.set_stylebox(state, "CheckBox", box(Color.TRANSPARENT, RADIUS, 6, 6))
	t.set_icon("unchecked", "CheckBox", checkbox_icon(c.accent, false))
	t.set_icon("checked", "CheckBox", checkbox_icon(c.accent, true))

	t.set_constant("separation", "VBoxContainer", 12)
	t.set_constant("separation", "HBoxContainer", 12)
	return t


static func picture(texture: Texture2D, size_px: float) -> TextureRect:
	"""A square image; the big smooth ones are imported with mipmaps, so they stay clean when small"""
	var rect := TextureRect.new()
	rect.texture = texture
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(size_px, size_px)
	rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return rect


static func label(text: String, font_size: int, color: Color, weight := WEIGHT_BOLD) -> Label:
	"""A label with its own size and colour, outside the styles of the theme"""
	var result := Label.new()
	result.text = text
	result.add_theme_font_override("font", font(weight))
	result.add_theme_font_size_override("font_size", Settings.font_size(font_size))
	result.add_theme_color_override("font_color", color)
	return result


static func fit(fitted: Label, base: int, smallest: int) -> void:
	"""One line that shrinks to its width, down to a size whatever the text setting, then ends with an ellipsis
	(names go up to 20 characters)"""
	fitted.clip_text = true
	fitted.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	fitted.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var full := Settings.font_size(base)
	fitted.custom_minimum_size.y = fitted.get_theme_font("font").get_height(full)  # Whatever the size it ends up with
	var shrink := func():
		var width := fitted.get_theme_font("font").get_string_size(fitted.text, HORIZONTAL_ALIGNMENT_LEFT, -1, full).x
		var fitting := clampi(floori(full * fitted.size.x / maxf(width, 1.0)), mini(smallest, full), full)
		if fitting != fitted.get_theme_font_size("font_size"):
			fitted.add_theme_font_size_override("font_size", fitting)
	fitted.resized.connect(shrink)
	fitted.draw.connect(shrink)  # The text changed


static func block_color(c: Dictionary) -> Color:
	"""Fill of the blocks of ice: podium, tiles, cards"""
	return c.background.lerp(c.ice, 0.24)


static func ice_block(c: Dictionary, edge: Color, edge_height: int, pad_x: float, pad_top: float, pad_bottom := 0.0) -> PanelContainer:
	"""A block of ice with a coloured top edge, lit from above"""
	var block := PanelContainer.new()
	var style := box(block_color(c), 0, pad_x, pad_bottom, edge)
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.border_width_top = edge_height
	style.content_margin_top = pad_top
	block.add_theme_stylebox_override("panel", style)
	block.draw.connect(func():
		var area := block.size
		block.draw_polygon([Vector2(0, edge_height), Vector2(area.x, edge_height), area, Vector2(0, area.y)],
			[Color(c.ice_light, 0.12), Color(c.ice_light, 0.12), Color(c.ice_light, 0), Color(c.ice_light, 0)]))
	return block


static func stat_tile(c: Dictionary, value: String, caption: String, value_size: int, color: Color) -> PanelContainer:
	"""A number big on a block of ice, with what it counts under it"""
	var tile := ice_block(c, color, 5, 8, 8, 8)
	tile.get_theme_stylebox("panel").set_corner_radius_all(12)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var texts := VBoxContainer.new()
	texts.add_theme_constant_override("separation", -4)
	tile.add_child(texts)
	var number := label(value, value_size, color)
	fit(number, value_size, 20)
	var name_label := label(caption, 18, Color(c.text, 0.88), WEIGHT_REGULAR)
	fit(name_label, 18, 13)
	for line in [number, name_label]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		texts.add_child(line)
	return tile


static func wordmark(width: float) -> TextureRect:
	"""The "ICE SKATING" lettering, with the rink's sheen sweeping over it"""
	var texture: Texture2D = preload("res://assets/logo/wordmark.png")
	var title := picture(texture, 0)
	title.custom_minimum_size = Vector2(width, width * texture.get_height() / texture.get_width())
	title.material = ShaderMaterial.new()
	title.material.shader = preload("res://art/shader/ice_sheen.gdshader")
	title.material.set_shader_parameter("sheen_color", Color(1, 1, 1, 0.7))
	title.material.set_shader_parameter("sheen_spacing", 900.0)
	title.material.set_shader_parameter("sheen_width", 30.0)
	return title


static func tile_icon(theme_name: String, atlas_cell: Vector2i, size_px: float) -> TextureRect:
	"""A floor tile of the theme as an icon"""
	var atlas := AtlasTexture.new()
	atlas.atlas = load(ArtPalette.FLOOR_TEXTURE % theme_name)
	atlas.region = Rect2(atlas_cell * 32, Vector2(32, 32))
	var icon := picture(atlas, size_px)
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return icon


static func icon(shapes: String, size_px: int, color: Color, height_px := size_px) -> Texture2D:
	"""A small icon from SVG shapes, drawn again at the resolution of the screen: sharp on every monitor"""
	return DPITexture.create_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" fill="#%s" fill-opacity="%f">%s</svg>'
		% [size_px, height_px, color.to_html(false), color.a, shapes])


static func podium_icon(color: Color) -> Texture2D:
	"""Leaderboard icon: a three-step podium"""
	return icon('<path d="M1 10h6v11h-6zM8 4h6v17h-6zM15 13h6v8h-6z"/>', 22, color)


static func crown_icon(color: Color, outline: Color) -> Texture2D:
	"""Crown of the first in the leaderboards"""
	return icon('<path d="M3 21 1 5l9 6 7-10 7 10 9-6-2 16z" stroke="#%s" stroke-width="2" stroke-linejoin="round"/>' % outline.to_html(false), 34, color, 24)


static func tick_icon(color: Color) -> Texture2D:
	return icon('<path d="M3 11.5l5.5 5.5L19 5.5" fill="none" stroke="#%s" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"/>' % color.to_html(false), 22, color)


static func trophy_icon(color: Color) -> Texture2D:
	return icon('<path d="M6 2h10v7a5 5 0 0 1-10 0zM9.5 13h3v4h-3zM6.5 17h9v3h-9z"/><path d="M6 4H2.5v2.5A4 4 0 0 0 6.5 10M16 4h3.5v2.5A4 4 0 0 1 15.5 10" fill="none" stroke="#%s" stroke-width="1.8"/>' % color.to_html(false), 22, color)


static func heart_icon(color: Color, full: bool, size_px := 28) -> Texture2D:
	"""A life: full, or lost (only the outline, with a crack)"""
	var heart := '<path d="M14 24.5 4.2 14.6a6.2 6.2 0 0 1 8.8-8.8l1 1 1-1a6.2 6.2 0 0 1 8.8 8.8z" %s/>'
	var stroke := 'fill="none" stroke="#%s" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"' % color.to_html(false)
	var crack := '<path d="M14 7.5l-2.6 4.5 4.6 2.6-2.4 4.6" %s/>' % stroke
	return icon(heart % ("" if full else stroke) + ("" if full else crack), size_px, color)


static func person_icon(color: Color) -> Texture2D:
	"""Account icon: head and shoulders"""
	return icon('<circle cx="11" cy="6.5" r="5"/><path d="M2.1 20.5a9 9 0 0 1 17.8 0z"/>', 22, color)


static func dot_texture(size_px: int, color: Color = Color.WHITE) -> Texture2D:
	"""A filled circle (status dot, slider grabber), half as wide as the texture"""
	return icon('<circle cx="%f" cy="%f" r="%f"/>' % [size_px / 2.0, size_px / 2.0, size_px * 0.23], size_px, color)


static func checkbox_icon(color: Color, checked: bool) -> Texture2D:
	"""A rounded square, with a tick when checked"""
	var stroke := 'fill="none" stroke="#%s" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"' % color.to_html(false)
	var tick := '<path d="M9 16.5l5 5 9.5-11" %s/>' % stroke if checked else ""
	return icon('<rect x="3" y="3" width="26" height="26" rx="6" %s/>%s' % [stroke, tick], 32, color)


static func _button(t: Theme, type: String, fill: Color, font: Color, pad_x: float, pad_y: float, focus: Color, edge: Color = Color.TRANSPARENT) -> void:
	if type != "Button":
		t.set_type_variation(type, "Button")
	var edge_width := 1 if edge.a > 0 else 0
	var radius := 40 if type == "ChipButton" else RADIUS
	t.set_stylebox("normal", type, box(fill, radius, pad_x, pad_y, edge, edge_width))
	t.set_stylebox("hover", type, box(fill.lightened(0.12) if fill.a > 0 else Color(1, 1, 1, 0.06), radius, pad_x, pad_y, focus, 2))
	t.set_stylebox("pressed", type, box(fill.darkened(0.15) if fill.a > 0 else Color(0, 0, 0, 0.15), radius, pad_x, pad_y, focus, 2))
	t.set_stylebox("disabled", type, box(Color(fill, fill.a * 0.45), radius, pad_x, pad_y, edge, edge_width))
	t.set_stylebox("focus", type, box(Color.TRANSPARENT, radius, pad_x, pad_y, focus, 2))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(state, type, font)
	t.set_color("font_disabled_color", type, Color(font, 0.45))


static func _label(t: Theme, type: String, size: int, color: Color, weight := WEIGHT_REGULAR) -> void:
	t.set_type_variation(type, "Label")
	t.set_font_size("font_size", type, Settings.font_size(size))
	t.set_color("font_color", type, color)
	if weight != WEIGHT_REGULAR:
		t.set_font("font", type, font(weight))


static var _fonts := {}  # weight -> FontVariation of the project font


static func font(weight: int) -> Font:
	"""The project-wide UI font at a weight (variable fonts; a static font just stays as it is)"""
	if not _fonts.has(weight):
		var project_theme := ThemeDB.get_project_theme()
		var base: Font = project_theme.default_font if project_theme and project_theme.default_font else ThemeDB.fallback_font
		var variation := FontVariation.new()
		variation.base_font = base.base_font if base is FontVariation else base
		variation.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		variation.spacing_space = 2  # Fredoka kerns "e V" so tightly that two words look like one
		_fonts[weight] = variation
	return _fonts[weight]


static func preview_font(path: String) -> void:
	"""Screenshot tools: swap the project font for another font file (UI_FONT environment variable)"""
	var project_theme := ThemeDB.get_project_theme()
	project_theme.default_font = load(path)
	_fonts.clear()
	project_theme.set_font("bold_font", "RichTextLabel", font(WEIGHT_BOLD))
	project_theme.default_font = font(WEIGHT_REGULAR)
