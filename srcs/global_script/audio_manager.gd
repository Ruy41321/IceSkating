extends Node
class_name MyAudioManager
# Sound effects, music and ambience. Sounds are listed in EVENTS and made by tools/audio/ (chapter 11).
# Volumes live on the buses (default_bus_layout.tres). No bus effects: the Web does not play them.

const SFX_DIR := "res://assets/audio/sfx/"
# Levels: the same tune, by day and by night (theme of ArtPalette)
const MUSIC := {"menu": "res://assets/audio/music/lobby.ogg", "glacier": "res://assets/audio/music/level_day.ogg", "midnight": "res://assets/audio/music/level_night.ogg"}
const MUSIC_FADE := 0.7  # Seconds
const SILENCE_DB := -50.0
const DUCK_DB := -10.0  # The music steps back while a match ends
const DUCK_SHARE := 0.6  # For this part of the sound that takes its place
const AMBIENCE := {"glacier": "res://assets/audio/ambience/cave_day.ogg", "midnight": "res://assets/audio/ambience/cave_night.ogg"}

# count = files <name>_1 .. <name>_<count>, one picked at random; voices = how many can sound together;
# pitch = random change; vibration = phone pulse (Settings.vibrate)
const EVENTS := {
	"slide_start": {"count": 4, "voices": 2, "pitch": 0.1},
	"wall_stop": {"count": 4, "voices": 2, "pitch": 0.04, "vibration": "bump"},
	"wall_bump": {"count": 3, "voices": 1, "pitch": 0.05, "vibration": "bump"},
	"snow_stop": {"count": 4, "voices": 2, "pitch": 0.06},
	"ice_creak": {"count": 5, "voices": 3, "pitch": 0.08},
	"ice_break": {"count": 5, "voices": 6, "pitch": 0.04, "vibration": "ice_break"},
	"player_fall": {"count": 3, "voices": 2, "pitch": 0.03},
	"victory": {"count": 4, "voices": 1, "pitch": 0.0, "vibration": "win"},
	"game_over": {"count": 2, "voices": 1, "pitch": 0.0},
	"record": {"count": 1, "voices": 1, "pitch": 0.0},
	"life_lost": {"count": 1, "voices": 1, "pitch": 0.0},
	"belt": {"count": 2, "voices": 2, "pitch": 0.05},
	"player_bump": {"count": 3, "voices": 2, "pitch": 0.06, "vibration": "bump"},
	"friend_joined": {"count": 1, "voices": 1, "pitch": 0.0},
	"friend_left": {"count": 1, "voices": 1, "pitch": 0.0},
	"cave_drip": {"count": 5, "voices": 1, "pitch": 0.12, "bus": "Ambience"},
	"click": {"count": 3, "voices": 2, "pitch": 0.04, "bus": "UI"},
	"select": {"count": 2, "voices": 2, "pitch": 0.0, "bus": "UI"},
	"start": {"count": 1, "voices": 1, "pitch": 0.0, "bus": "UI"},
	"sheet_open": {"count": 2, "voices": 1, "pitch": 0.05, "bus": "UI"},
	"sheet_close": {"count": 2, "voices": 1, "pitch": 0.05, "bus": "UI"},
	"error": {"count": 1, "voices": 1, "pitch": 0.0, "bus": "UI"},
}
const MAX_VOICES := 12
const REPEAT_GUARD_MS := 40  # The same event twice in the same instant is heard once
const VOLUME_SPREAD_DB := 1.5
const ICE_CHAIN_STEP := 0.08  # Seconds between two tiles breaking
const ICE_CHAIN_MAX := 6
const DRIP_PAUSE := Vector2(9.0, 24.0)  # Shortest and longest silence between two drops, in seconds
const RECORD_MIN_STREAK := 3  # A first win is a record too, but not one to celebrate
const RECORD_DELAY := 1.9  # After the victory, whose end gives way to it
const RECORD_FADE := 0.25
const STREAK_STEPS := [3, 5, 10]  # Wins in a row that make the victory sound richer

# Volumes chosen by the player (0.0 - 1.0); saved by AudioOptionsManager
var master_volume := 0.8
var sfx_volume := 0.8
var ui_volume := 0.6
var music_volume := 0.5

var win_streak := 0  # Ranked: the streak of the server. Other modes: levels won in a row since the start

var bgm_player := AudioStreamPlayer.new()
var _music_tween: Tween
var _ducking := false  # The tween above is a step back, not a change of track
var _ambience_player := AudioStreamPlayer.new()
var _drip_timer := Timer.new()
var _voices: Array[AudioStreamPlayer] = []
var _streams := {}  # Event -> its AudioStreams
var _last_variant := {}
var _last_time := {}
var _glide_stream: AudioStreamWAV


func _ready() -> void:
	AudioOptionsManager.load_saved_volume_settings()
	update_volume_levels()
	if "--server" in OS.get_cmdline_args() or OS.has_feature("dedicated_server"):
		return  # Nobody listens: no streams loaded, every call below does nothing
	for i in MAX_VOICES:
		var voice := AudioStreamPlayer.new()
		_voices.append(voice)
		add_child(voice)
	for event in EVENTS:
		_streams[event] = range(1, EVENTS[event].count + 1).map(func(i): return load("%s%s_%d.wav" % [SFX_DIR, event, i]))
	_glide_stream = load(SFX_DIR + "glide_loop.wav")
	_glide_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_glide_stream.loop_end = roundi(_glide_stream.get_length() * _glide_stream.mix_rate)
	bgm_player.bus = "Music"
	add_child(bgm_player)
	_ambience_player.bus = "Ambience"
	add_child(_ambience_player)
	_drip_timer.one_shot = true
	_drip_timer.timeout.connect(_on_drip)
	add_child(_drip_timer)
	_wait_for_drip()
	GlobalVariables.d_info("AudioManager initialized", "AUDIO")

#region VOLUME

func set_master_volume(volume: float) -> void:
	master_volume = clampf(volume, 0.0, 1.0)
	update_volume_levels()

func set_sfx_volume(volume: float) -> void:
	sfx_volume = clampf(volume, 0.0, 1.0)
	update_volume_levels()

func set_ui_volume(volume: float) -> void:
	ui_volume = clampf(volume, 0.0, 1.0)
	update_volume_levels()

func set_music_volume(volume: float) -> void:
	music_volume = clampf(volume, 0.0, 1.0)
	update_volume_levels()

func update_volume_levels() -> void:
	"""The ambience has no slider of its own: its bus goes through the effects one"""
	var volumes := {"Master": master_volume, "SFX": sfx_volume, "UI": ui_volume, "Music": music_volume}
	for bus in volumes:
		var index := AudioServer.get_bus_index(bus)
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volumes[bus], 0.0001)))
		AudioServer.set_bus_mute(index, volumes[bus] == 0.0)

#endregion

#region SOUND EFFECTS

func play_ui_sound(sound_type: String) -> void:
	play_sound(sound_type)


func play_game_sfx(event: String, volume_db := 0.0, pitch := 1.0) -> void:
	"""Something the player did: its sound and the matching phone vibration (when enabled in the settings)"""
	if EVENTS.has(event) and EVENTS[event].has("vibration"):
		Settings.vibrate(EVENTS[event].vibration)
	play_sound(event, volume_db, pitch)


func play_sound(event: String, volume_db := 0.0, pitch := 1.0, variant := -1) -> void:
	"""Play an event of EVENTS; variant = which file, -1 = any but the last one heard"""
	if not EVENTS.has(event):
		GlobalVariables.d_warning("Unknown sound: " + event, "AUDIO")
		return
	var now := Time.get_ticks_msec()
	if not _streams.has(event) or now - _last_time.get(event, -REPEAT_GUARD_MS) < REPEAT_GUARD_MS:
		return
	_last_time[event] = now
	var config: Dictionary = EVENTS[event]
	if variant < 0:
		variant = (_last_variant.get(event, 0) + randi_range(1, config.count - 1)) % config.count
	_last_variant[event] = variant
	if event in ["victory", "game_over", "record"]:
		_duck_music(_streams[event][variant].get_length() * DUCK_SHARE)
	var voice := _free_voice(event, config.voices)
	voice.stream = _streams[event][variant]
	voice.bus = config.get("bus", "SFX")
	voice.volume_db = volume_db + randf_range(-VOLUME_SPREAD_DB, 0.0)
	voice.pitch_scale = pitch * randf_range(1.0 - config.pitch, 1.0 + config.pitch)
	voice.set_meta("event", event)
	voice.set_meta("time", now)
	voice.play()


func _free_voice(event: String, limit: int) -> AudioStreamPlayer:
	"""The oldest voice of the event when it already has all of its own; otherwise a silent one, or the oldest of all"""
	var playing := _voices.filter(func(voice): return voice.playing)
	var same := playing.filter(func(voice): return voice.get_meta("event") == event)
	if same.size() < limit:
		if playing.size() < _voices.size():
			return _voices.filter(func(voice): return not voice.playing)[0]
		same = playing
	return same.reduce(func(a, b): return a if a.get_meta("time") <= b.get_meta("time") else b)


func play_ice_chain(tiles: int, volume_db := 0.0) -> void:
	"""Tiles broken by one slide: they are heard one after the other, each a little higher"""
	for i in mini(tiles, ICE_CHAIN_MAX):
		if i > 0:
			await get_tree().create_timer(ICE_CHAIN_STEP).timeout
		play_sound("ice_break", volume_db - i * 0.7, 1.0 + i * 0.07)


func play_victory() -> void:
	"""Exit reached: the sound grows with the streak this win is about to make"""
	Settings.vibrate("win")
	play_sound("victory", 0.0, 1.0, victory_variant(win_streak + 1))


static func victory_variant(streak: int) -> int:
	return STREAK_STEPS.filter(func(step): return streak >= step).size()


func play_record(streak: int, best: int) -> void:
	"""Ranked: this win made the longest streak ever of the player"""
	if streak > best and streak >= RECORD_MIN_STREAK:
		await get_tree().create_timer(RECORD_DELAY).timeout
		for voice in _voices:
			if voice.playing and voice.get_meta("event") == "victory":
				var fade := create_tween()
				fade.tween_property(voice, "volume_db", SILENCE_DB, RECORD_FADE)
				fade.tween_callback(voice.stop)
		play_sound("record")


func _on_drip() -> void:
	if _ambience_player.playing:
		play_sound("cave_drip", randf_range(-6.0, 0.0))
	_wait_for_drip()


func _wait_for_drip() -> void:
	_drip_timer.start(randf_range(DRIP_PAUSE.x, DRIP_PAUSE.y))


func new_glide_player() -> AudioStreamPlayer:
	"""The loop of the blades on ice: every player owns one and drives it (PlayerBase)"""
	var player := AudioStreamPlayer.new()
	player.stream = _glide_stream
	player.bus = "SFX"
	return player

#endregion

#region MUSIC AND AMBIENCE

func play_background_music(music_type: String) -> void:
	"""music_type: "menu" or "level". The track already playing goes on: a new level or a retry does not restart it"""
	var theme := ArtPalette.current_theme()
	play_ambience(theme)
	if not bgm_player.is_inside_tree():
		return
	var stream: AudioStreamOggVorbis = load(MUSIC["menu" if music_type == "menu" else theme])
	if bgm_player.playing and bgm_player.stream == stream:
		return
	stream.loop = true
	_new_music_tween()
	if bgm_player.playing:
		_music_tween.tween_property(bgm_player, "volume_db", SILENCE_DB, MUSIC_FADE)
	_music_tween.tween_callback(func():
		bgm_player.stream = stream
		bgm_player.volume_db = SILENCE_DB
		bgm_player.play())
	_music_tween.tween_property(bgm_player, "volume_db", 0.0, MUSIC_FADE).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)


func _new_music_tween() -> void:
	if _music_tween:
		_music_tween.kill()
	_ducking = false
	_music_tween = create_tween()  # Goes on while the game is paused, as the music does


func _duck_music(seconds: float) -> void:
	if not bgm_player.playing or (_music_tween and _music_tween.is_running() and not _ducking):
		return  # The track is changing
	_new_music_tween()
	_ducking = true
	_music_tween.tween_property(bgm_player, "volume_db", DUCK_DB, 0.08)
	_music_tween.tween_interval(seconds)
	_music_tween.tween_property(bgm_player, "volume_db", 0.0, 0.8)


func play_ambience(theme: String) -> void:
	"""The air of the cave, day or night"""
	if not _ambience_player.is_inside_tree():
		return
	var stream: AudioStreamOggVorbis = load(AMBIENCE[theme])
	if _ambience_player.stream != stream or not _ambience_player.playing:
		stream.loop = true
		_ambience_player.stream = stream
		_ambience_player.play()

#endregion
