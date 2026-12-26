extends RefCounted
# Sounds: every event has its files, voices respect their limits, saved volumes reach the buses, the victory
# grows with the streak, the music follows place and theme, and a real slide plays start, glide, creak, stop and ice in a chain.
# Run through tests/run_tests.gd.

const GRID: Array = ["MMMMMMMM", "MIGGDDGM", "MMMMMMMM"]

var failures := 0


func run() -> int:
	var tree: SceneTree = Engine.get_main_loop()
	for event in AudioManager.EVENTS:
		var streams: Array = AudioManager._streams[event]
		check(streams.size() == AudioManager.EVENTS[event].count and streams.all(func(s): return s is AudioStreamWAV), event + " has its files")

	var sources := FileAccess.get_file_as_string("res://assets/audio/SOURCES.md")
	check(AudioManager.EVENTS.keys().all(func(event): return sources.contains("`%s`" % event)), "every sound has its origin and licence recorded")

	var saved := [AudioManager.master_volume, AudioManager.sfx_volume, AudioManager.ui_volume, AudioManager.music_volume]
	AudioManager.set_sfx_volume(0.5)
	AudioManager.set_music_volume(0.0)
	check(is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), linear_to_db(0.5)), "effects slider sets its bus")
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "volume 0 is silence")
	check(AudioServer.get_bus_send(AudioServer.get_bus_index("Ambience")) == &"SFX", "ambience follows the effects slider")
	AudioManager.set_master_volume(saved[0])
	AudioManager.set_sfx_volume(saved[1])
	AudioManager.set_ui_volume(saved[2])
	AudioManager.set_music_volume(saved[3])

	for i in 5:
		AudioManager._last_time.clear()  # Skip the guard against the same sound twice in one instant
		AudioManager.play_sound("wall_stop")
	check(sounding("wall_stop") == 2, "wall_stop keeps to its voices")
	AudioManager.play_sound("wall_stop")
	AudioManager.play_sound("nothing")
	check([1, 2, 3, 5, 9, 10, 40].map(AudioManager.victory_variant) == [0, 0, 1, 2, 2, 3, 3], "victory grows at 3, 5 and 10 wins")

	AudioManager.play_background_music("menu")
	check(await music_is("menu"), "the lobby has its track")
	for theme in ["glacier", "midnight"]:
		ArtPalette.theme_override = theme
		AudioManager.play_background_music("level")
		check(await music_is(theme), theme + " levels have their track")
	var position := AudioManager.bgm_player.get_playback_position()
	AudioManager.play_background_music("level")
	check(not AudioManager._music_tween.is_running() and AudioManager.bgm_player.get_playback_position() >= position, "a retry does not restart the music")
	AudioManager._last_time.clear()
	AudioManager.play_sound("victory", 0.0, 1.0, 0)
	await tree.create_timer(0.3).timeout
	check(is_equal_approx(AudioManager.bgm_player.volume_db, AudioManager.DUCK_DB), "the music steps back for the victory")
	await tree.create_timer(AudioManager._streams.victory[0].get_length() * AudioManager.DUCK_SHARE + 1.0).timeout
	check(is_zero_approx(AudioManager.bgm_player.volume_db), "and comes back")
	ArtPalette.theme_override = ""

	silence()
	AudioManager._last_time.clear()
	AudioManager.play_sound("victory", 0.0, 1.0, 3)  # The longest one
	AudioManager.play_record(2, 1)
	AudioManager.play_record(6, 6)
	AudioManager.play_record(7, 6)
	await tree.create_timer(AudioManager.RECORD_DELAY + 0.2).timeout
	check(sounding("record") == 1, "only a longer streak than the best one, from 3 wins, is a record")
	await tree.create_timer(AudioManager.RECORD_FADE + 0.2).timeout
	check(sounding("victory") == 0 and sounding("record") == 1, "the victory gives way to the record")
	check(is_equal_approx(AudioManager.bgm_player.volume_db, AudioManager.DUCK_DB), "and the music waits for its end")
	LevelManager.is_ranked_mode = true
	LevelManager.reset_bonus_life_for_new_level()
	LevelManager.on_match_restarted()
	LevelManager.on_match_restarted()
	check(sounding("life_lost") == 1, "the bonus life lost is heard once")
	LevelManager.is_ranked_mode = false
	LevelManager.reset_bonus_life_for_new_level()

	silence()
	var map: LevelTileMap = load("res://scene/levels/tileMap/BaseTileMap.tscn").instantiate()
	tree.root.add_child(map)
	var grid := GRID.duplicate()
	map.build(grid)
	var skater := make_skater(map)
	tree.root.add_child(skater)
	skater.reset_on(grid, Vector2i(1, 1))
	await tree.process_frame
	var heard := {}
	skater.set_movement_direction(PlayerBase.MoveDirection.RIGHT)
	skater.process_movement_request()
	for i in 200:
		await tree.physics_frame
		for voice in AudioManager._voices:
			if voice.playing:
				heard[voice.get_meta("event")] = true
		if skater._glide and skater._glide.playing:
			heard["glide"] = true
		if i == 199:
			check(sounding("ice_break") <= 2 and skater.map_grid[1][4] == "B" and skater.map_grid[1][5] == "B", "two tiles broken")
	for event in ["slide_start", "glide", "ice_creak", "wall_stop", "ice_break"]:
		check(heard.has(event), "a slide plays " + event)
	check(not skater._glide.playing, "the glide ends with the slide")
	heard.clear()
	silence()
	skater.set_movement_direction(PlayerBase.MoveDirection.UP)
	skater.process_movement_request()
	check(sounding("wall_bump") == 1, "pushing against a wall")
	silence()
	skater.reset_on(["MMMMMM", "MIG1GM", "MMMMMM"], Vector2i(1, 1))
	skater.set_movement_direction(PlayerBase.MoveDirection.RIGHT)
	skater.process_movement_request()
	for i in 40:
		await tree.physics_frame
		if sounding("belt") > 0:
			heard["belt"] = true
	check(heard.has("belt"), "a conveyor is heard")
	skater.queue_free()
	map.queue_free()
	await tree.process_frame
	return failures


func music_is(track: String) -> bool:
	"""Once the change of track is over"""
	while AudioManager._music_tween.is_running():
		await Engine.get_main_loop().process_frame
	return AudioManager.bgm_player.playing and AudioManager.bgm_player.stream == load(AudioManager.MUSIC[track]) and is_zero_approx(AudioManager.bgm_player.volume_db)


func make_skater(map: LevelTileMap) -> LobbySkater:
	"""As the lobby builds it (start_menu.gd)"""
	var player: Node = load("res://scene/player/playerOffline/PlayerOffline.tscn").instantiate()
	player.get_node("PlayerCam").free()
	player.set_script(LobbySkater)
	player.tilemap = map
	return player


func sounding(event: String) -> int:
	return AudioManager._voices.filter(func(voice): return voice.playing and voice.get_meta("event") == event).size()


func silence() -> void:
	for voice in AudioManager._voices:
		voice.stop()
	AudioManager._last_time.clear()


func check(condition: bool, what: String) -> void:
	if not condition:
		failures += 1
		print("  FAILED: ", what)
