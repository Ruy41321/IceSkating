class_name PlayerFinale
extends Node2D
## How a level ends for a player: into a hole (splash, up again with the eyes out of the water, under) or up the
## stairs of the exit, one step per note of the victory, with a jump into the light. Child of the player, created by
## PlayerBase; it moves the Body and hides it at the end. The game waits for `finished`.

signal finished(has_win: bool)

const PLAYING := "player_finale"  # Group of the ones not over yet
const MATERIAL := preload("res://art/shader/player_finale.gdshader")

const WATER := 5.0  # Surface of the hole, below the centre of the tile
const IN_WATER_SCALE := 0.8  # To fit in the hole
const UNDER := 44.0  # How far the sprite goes down to be all under water
const RING_SECONDS := 0.55
const RING_RADIUS := Vector2(6, 15)  # Of a ripple, at its birth and at its end
const FLATNESS := 0.6

const BACK_STEPS := [7, 9, 7, 9]  # Frames of the walk, seen from behind
const STEP_SECONDS := 0.18  # The rhythm of the victory (tools/audio/make_music.py), whose beat lands after 4 steps
const STEP_RISE := 6.0
const STEP_SHRINK := 0.04
const FRONT_JUMP := 3  # Frame

var _body: Node2D
var _sprite: Sprite2D
var _shadow: Sprite2D
var _palette: Dictionary
var _tween: Tween
var _rings: Array[float] = []  # Age of every ripple
var _collar := 0.0  # Foam around the player, 0-1


func _init(body: Node2D) -> void:
	_body = body
	_sprite = body.get_node("Sprite2D")
	_shadow = body.get_node("Shadow")
	set_process(false)


func is_playing() -> bool:
	return is_in_group(PLAYING)


func reset() -> void:
	"""The player as before the finale"""
	if _tween:
		_tween.kill()
	remove_from_group(PLAYING)
	_rings.clear()
	_collar = 0.0
	queue_redraw()
	_sprite.material = null
	_sprite.position = Vector2.ZERO
	_shadow.modulate.a = 1.0
	_body.position = Vector2.ZERO
	_body.scale = Vector2.ONE
	_body.modulate.a = 1.0
	_body.show()


func fall(skin: String) -> void:
	_start()
	_sprite.frame = 0
	var afloat := _depth_with_out(IceStage.WATERLINES.get(skin, IceStage.WATERLINE))
	_tween.tween_property(_shadow, "modulate:a", 0.0, 0.08)
	_tween.parallel().tween_property(_body, "scale", Vector2(0.72, 0.95), 0.1)
	_tween.parallel().tween_method(_sink, 0.0, UNDER - 8.0, 0.14).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_tween.parallel().tween_callback(_splash.bind(22, 95.0)).set_delay(0.07)
	_tween.tween_property(_body, "scale", Vector2.ONE * IN_WATER_SCALE, 0.12)
	_tween.parallel().tween_method(_sink, UNDER - 8.0, afloat - 3.0, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	_tween.tween_callback(_ripple)
	_tween.tween_method(_sink, afloat - 3.0, afloat + 1.0, 0.24).set_trans(Tween.TRANS_SINE)
	_tween.tween_method(_sink, afloat + 1.0, UNDER, 0.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_tween.tween_callback(_splash.bind(6, 45.0))
	_tween.tween_callback(_body.hide)
	_tween.parallel().tween_property(self, "_collar", 0.0, 0.1)
	_end(false, 0.2)


func climb() -> void:
	_start()
	_sprite.flip_h = false
	for i in BACK_STEPS.size():
		_tween.tween_callback(_sprite.set_frame.bind(BACK_STEPS[i]))
		_tween.tween_property(_body, "position:y", -STEP_RISE * (i + 1), STEP_SECONDS)
		_tween.parallel().tween_property(_body, "scale", Vector2.ONE * (1.0 - STEP_SHRINK * (i + 1)), STEP_SECONDS)
		_tween.parallel().tween_method(_hop.bind(4.0), 0.0, 1.0, STEP_SECONDS)
	_tween.tween_callback(_sprite.set_frame.bind(FRONT_JUMP))
	_tween.tween_callback(_sparkle)
	_tween.tween_method(_hop.bind(11.0), 0.0, 1.0, 0.34)
	_tween.tween_callback(_sprite.set_frame.bind(0))
	_tween.tween_method(_set_light, 0.0, 1.0, 0.2)
	_tween.parallel().tween_property(_body, "scale", Vector2(0.55, 1.0), 0.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_tween.parallel().tween_property(_body, "modulate:a", 0.0, 0.18).set_delay(0.12)
	_tween.tween_callback(_body.hide)
	_end(true, 0.0)


func _start() -> void:
	reset()
	add_to_group(PLAYING)
	_palette = ArtPalette.get_palette(ArtPalette.current_theme())
	_sprite.material = ShaderMaterial.new()
	_sprite.material.shader = MATERIAL
	_sprite.material.set_shader_parameter("light_color", _palette.accent.lightened(0.6))
	_tween = create_tween()


func _end(has_win: bool, pause: float) -> void:
	_tween.tween_interval(pause)
	_tween.tween_callback(remove_from_group.bind(PLAYING))
	_tween.tween_callback(finished.emit.bind(has_win))


#region STAIRS

func _hop(progress: float, height: float) -> void:
	_sprite.position.y = -height * sin(progress * PI)


func _set_light(amount: float) -> void:
	_sprite.material.set_shader_parameter("light", amount)
	_shadow.modulate.a = 1.0 - amount


func _sparkle() -> void:
	var glints := _burst(20, _palette.accent.lightened(0.5), 85.0, 0.6)
	if glints:
		glints.position = _body.position
		glints.spread = 180.0
		glints.gravity = Vector2(0, 70)

#endregion

#region WATER

func _depth_with_out(height: float) -> float:
	"""How far down the sprite is with this much of the character out of the water"""
	return WATER / IN_WATER_SCALE + PlayerSkins.SIZE / 2.0 - IceStage.CHARACTER_REGION.position.y - height


func _sink(depth: float) -> void:
	_sprite.position.y = depth
	_sprite.material.set_shader_parameter("waterline", 0.5 + (WATER / _body.scale.y - depth) / PlayerSkins.SIZE)


func _splash(drops: int, speed: float) -> void:
	_ripple()
	_collar = 1.0
	var burst := _burst(drops, _palette.rim, speed, 0.5)
	if burst:
		burst.position.y = WATER
		burst.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
		burst.emission_sphere_radius = 7.0
		burst.direction = Vector2.UP
		burst.spread = 40.0
		burst.gravity = Vector2(0, 330)


func _ripple() -> void:
	_rings.append(0.0)
	set_process(true)


func _process(delta: float) -> void:
	for i in _rings.size():
		_rings[i] += delta
	_rings = _rings.filter(func(age): return age < RING_SECONDS)
	set_process(is_playing() or not _rings.is_empty())
	queue_redraw()


func _draw() -> void:
	for age in _rings:
		var life := age / RING_SECONDS
		_draw_ellipse(lerpf(RING_RADIUS.x, RING_RADIUS.y, sqrt(life)), Color(_palette.rim, 0.8 * (1.0 - life)), 0.0, TAU)
	if _collar > 0:
		_draw_ellipse(10.5, Color(_palette.rim, 0.85 * _collar), 0.0, PI)  # Only in front of the player


func _draw_ellipse(radius: float, color: Color, from: float, to: float) -> void:
	draw_set_transform(Vector2(0, WATER - 2.0), 0.0, Vector2(1, FLATNESS))
	draw_arc(Vector2.ZERO, radius, from, to, 32, color, 1.8, true)

#endregion


func _burst(amount: int, color: Color, speed: float, seconds: float) -> CPUParticles2D:
	"""Particles thrown once from here, null when the setting is off"""
	if not Settings.particles_enabled():
		return null
	var particles := CPUParticles2D.new()
	particles.z_index = 3  # Over the walls, like the ice shards
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.amount = amount
	particles.lifetime = seconds
	particles.initial_velocity_min = speed * 0.4
	particles.initial_velocity_max = speed
	particles.scale_amount_min = 1.0
	particles.scale_amount_max = 2.5
	particles.color_ramp = Gradient.new()
	particles.color_ramp.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	particles.color_ramp.colors = PackedColorArray([Color.WHITE, color, Color(color, 0.0)])
	particles.finished.connect(particles.queue_free)
	add_child(particles)
	particles.emitting = true
	return particles
