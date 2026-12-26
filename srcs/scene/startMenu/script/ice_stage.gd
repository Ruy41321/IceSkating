class_name IceStage
extends Control
## A slab of ice with characters on it, drawn in code: end of match, account, character choice, waiting for a
## friend. The poses are made from the frames of the character sheets (LAYOUT in tools/art/render_characters.py).
## With "Snow and particles" off everything stands still.

enum Pose { IDLE, SPIN, CELEBRATE, FALLEN }

const CHARACTER_REGION := Rect2(6, 1.5, 36, 38.5)  # Of the 48 px frame: every skin fits, the feet at the bottom
const MOVING_REGION := Rect2(3, 1.5, 42, 38.5)  # Arms and pigtails too, in every frame
const WATERLINE := 22.0  # Fallen: how much is out of the water, the eyes but not the smile
const WATERLINES := {"yeti": 17.5}  # Characters with a lower face
const BOB := 5.0
const FEET := 4.0  # How far the feet are below the centre of the slab
const THICKNESS := 14.0
const FLATNESS := 0.24  # Height of the ellipses for their width, like the characters seen from a little above
const HOLE := 0.62  # Size of the hole compared to the slab
const BREATH_SECONDS := 0.75
const SPIN_EVERY := 3.4
const SPIN_FRAME_SECONDS := 0.1
const SPIN_FRAMES := [[0, false], [10, false], [6, false], [10, true]]  # Frame, mirrored
const HOP_SECONDS := 0.55
const HOP_FRAMES := [3, 5]

var theme_name := ArtPalette.current_theme()  # The lobby sets its own

var _palette: Dictionary
var _pose := Pose.IDLE
var _time := 0.0
var _character_height: float
var _figures: Array[TextureRect] = []
var _front := Control.new()  # Water in front of a fallen character
var _confetti: CPUParticles2D
var _shadow := GradientTexture2D.new()  # Soft spot under the feet


func _init(width: float, character_height: float) -> void:
	_character_height = character_height
	custom_minimum_size.x = width
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shadow.fill = GradientTexture2D.FILL_RADIAL
	_shadow.fill_from = Vector2(0.5, 0.5)
	_shadow.fill_to = Vector2(1, 0.5)
	_shadow.gradient = _gradient([Color.WHITE, Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	_front.draw.connect(_draw_front)
	add_child(_front)
	resized.connect(_animate)


func show_characters(skins: Array, pose := Pose.IDLE, style := 1) -> void:
	"""Who is on the ice, from the left. "" = the silhouette of somebody who is not here yet"""
	_palette = ArtPalette.get_palette(theme_name)
	_pose = pose
	_time = 0.0
	for figure in _figures:
		remove_child(figure)
		figure.queue_free()
	_figures.clear()
	for skin in skins:
		var figure := LobbyStyle.picture(SkinMenu.crop(skin, style, MOVING_REGION), 0)
		figure.set_meta("skin", skin)
		figure.set_meta("first_frame", figure.texture.region.position.x)
		if skin == "":
			figure.self_modulate = Color(_palette.background, 0.45)
			_add_question_mark(figure)
		figure.size = MOVING_REGION.size * _scale()
		figure.stretch_mode = TextureRect.STRETCH_SCALE
		add_child(figure)
		_figures.append(figure)
	move_child(_front, -1)
	var height: float = _out_of_water(skins[0]) if pose == Pose.FALLEN else _character_height
	custom_minimum_size.y = _hop_height() + height + _radius().y + THICKNESS + 2
	if _confetti:
		_confetti.queue_free()
		_confetti = null
	if pose == Pose.CELEBRATE and Settings.particles_enabled():
		_add_confetti()
	set_process(Settings.particles_enabled())
	_animate()


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_time += delta
		_animate()


func _animate() -> void:
	"""Every figure in its frame and place for the current time"""
	for i in _figures.size():
		var figure := _figures[i]
		var frame := 0 if figure.self_modulate.a < 1 else int(_time / BREATH_SECONDS) % 2  # A silhouette stands still
		var mirrored := false
		var place := _feet_of(i) - Vector2(figure.size.x / 2.0, figure.size.y)
		match _pose:
			Pose.SPIN:
				var step := int((fmod(_time, SPIN_EVERY) - SPIN_EVERY) / SPIN_FRAME_SECONDS) + 2 * SPIN_FRAMES.size()
				if step > 0:  # The last moments of every cycle: two turns
					frame = SPIN_FRAMES[step % SPIN_FRAMES.size()][0]
					mirrored = SPIN_FRAMES[step % SPIN_FRAMES.size()][1]
			Pose.CELEBRATE:
				frame = HOP_FRAMES[int(_time / HOP_SECONDS) % HOP_FRAMES.size()]
				place.y -= _hop(_time)
			Pose.FALLEN:
				frame = 0
				_sink(figure, _out_of_water(figure.get_meta("skin")) - BOB * (0.5 + 0.5 * sin(_time * 2.2)))
				place.y = _centre().y - figure.size.y
		figure.texture.region.position.x = figure.get_meta("first_frame") + frame * figure.texture.atlas.get_height()
		figure.flip_h = mirrored
		figure.position = place
	queue_redraw()
	_front.queue_redraw()


func _sink(figure: TextureRect, height: float) -> void:
	"""Only what is out of the water"""
	figure.size.y = height
	figure.texture.region.size.y = height / _scale() * figure.texture.atlas.get_height() / PlayerSkins.SIZE


#region MEASURES

func _scale() -> float:
	return _character_height / MOVING_REGION.size.y


func _out_of_water(skin: String) -> float:
	return WATERLINES.get(skin, WATERLINE) * _scale()


func _hop_height() -> float:
	return _character_height * 0.16 if _pose == Pose.CELEBRATE else 0.0


func _hop(time: float) -> float:
	return absf(sin(time / HOP_SECONDS * PI)) * _hop_height()


func _radius() -> Vector2:
	return Vector2(1, FLATNESS) * custom_minimum_size.x * 0.48


func _centre() -> Vector2:
	"""Of the top of the slab"""
	return Vector2(size.x / 2.0, size.y - _radius().y - THICKNESS - 1)


func _feet_of(index: int) -> Vector2:
	return _centre() + Vector2((index - (_figures.size() - 1) / 2.0) * _character_height * 0.95, FEET)

#endregion

#region DRAWING

func _draw() -> void:
	if _palette.is_empty():
		return
	var centre := _centre()
	var radius := _radius()
	var side: Color = _palette.ice.lerp(_palette.background, 0.45)
	draw_colored_polygon(_arc(centre + Vector2(0, THICKNESS), radius, 0, PI) + _arc(centre, radius, PI, 0), side)
	draw_polyline(_arc(centre + Vector2(0, THICKNESS), radius, 0, PI), side, 1.5, true)
	var top := _arc(centre, radius, 0, TAU)
	var colors := PackedColorArray()
	for point in top:  # Lighter far away
		colors.append(_palette.ice_light.lerp(_palette.ice, inverse_lerp(centre.y - radius.y, centre.y + radius.y, point.y)))
	draw_polygon(top, colors)
	draw_polyline(top + PackedVector2Array([top[0]]), _palette.ice_light, 2.0, true)
	for glint in [[-0.72, 0.16], [-0.6, 0.1], [0.62, 0.14]]:  # Place across the slab, length
		var from := centre + radius * Vector2(glint[0], 0.35)
		draw_line(from, from + radius.x * glint[1] * Vector2(1, -0.55), Color(1, 1, 1, 0.55), 2.5, true)
	if _pose == Pose.FALLEN:
		_draw_water(self, PI, TAU)
		return
	for i in _figures.size():
		var near := 1.0 - 0.35 * (_hop(_time) / _hop_height() if _pose == Pose.CELEBRATE else 0.0)
		var shadow := Vector2(1, 0.32) * _character_height * 0.66 * near
		draw_texture_rect(_shadow, Rect2(_feet_of(i) - Vector2(0, 3) - shadow / 2.0, shadow), false, Color(_palette.background, 0.75))


func _draw_front() -> void:
	if _pose == Pose.FALLEN and not _palette.is_empty():
		_draw_water(_front, 0, PI)


func _draw_water(canvas: Control, from: float, to: float) -> void:
	"""Half of the hole: the far one is behind the character, the near one in front"""
	var centre := _centre()
	var radius := _radius() * HOLE
	canvas.draw_colored_polygon(_arc(centre, radius, from, to), _palette.water)
	for ring in 2:  # Ripples that widen and vanish
		var age := fmod(_time / 2.4 + ring * 0.5, 1.0)
		canvas.draw_polyline(_arc(centre, radius * lerpf(0.55, 0.95, age), from, to), Color(_palette.rim, 0.6 * (1.0 - age)), 2.0, true)
	canvas.draw_polyline(_arc(centre, radius, from, to), _palette.rim, 3.0, true)


static func _arc(centre: Vector2, radius: Vector2, from: float, to: float) -> PackedVector2Array:
	const STEPS := 40
	var points := PackedVector2Array()
	for i in STEPS + (0 if absf(to - from) == TAU else 1):
		points.append(centre + radius * Vector2.from_angle(lerpf(from, to, i / float(STEPS))))
	return points

#endregion

#region EXTRAS

func _add_question_mark(figure: Control) -> void:
	var mark := LobbyStyle.label("?", 34, _palette.accent)
	mark.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	mark.grow_horizontal = Control.GROW_DIRECTION_BOTH
	mark.grow_vertical = Control.GROW_DIRECTION_BOTH
	figure.add_child(mark)


func _add_confetti() -> void:
	"""Flakes of ice falling over the winner"""
	_confetti = CPUParticles2D.new()
	_confetti.texture = LobbyStyle.icon('<path d="M6 0l5 6-5 6-5-6z"/>', 12, Color.WHITE)
	_confetti.position = Vector2(custom_minimum_size.x / 2.0, 0)
	_confetti.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_confetti.emission_rect_extents = Vector2(custom_minimum_size.x * 0.46, 4)
	_confetti.amount = 34
	_confetti.lifetime = 2.6
	_confetti.preprocess = 1.2
	_confetti.direction = Vector2.DOWN
	_confetti.spread = 20.0
	_confetti.gravity = Vector2(0, 30)
	_confetti.initial_velocity_min = 25.0
	_confetti.initial_velocity_max = 60.0
	_confetti.angular_velocity_min = -220.0
	_confetti.angular_velocity_max = 220.0
	_confetti.scale_amount_min = 0.5
	_confetti.scale_amount_max = 1.2
	_confetti.color_initial_ramp = _gradient([_palette.accent, _palette.ice_light, LobbyStyle.TEXT])
	_confetti.color_ramp = _gradient([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	add_child(_confetti)


static func _gradient(colors: Array) -> Gradient:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	gradient.colors = PackedColorArray(colors)
	return gradient

#endregion
