extends Node
## Records two levels of "Play with a friend", by day and by night, from the room code in the lobby to the end screen,
## with the sound of the game. Two real processes play them over a local WebSocket (instead of EOS): this one hosts and
## is recorded; the friend is started by it without a window. Both send real input events.
## The maps come from the game's generator, where stopping against each other makes the way to the exit shorter; the
## moves are found with the rules of the server. Needs a real window, so do not pass --headless.
## The Dummy driver records the sound without playing it:
##   godot --path srcs
##       --audio-driver Dummy res://tools/art/CaptureMatch.tscn -- <output dir> [day seed] [night seed]
## It writes frames/*.jpg, frames.txt (their durations) and match.wav. Then, in the output dir, with ffmpeg:
##   ffmpeg -f concat -i frames.txt -i match.wav -r 60 -pix_fmt yuv420p -crf 28 -preset slow -shortest match.mp4
## To list other good seeds (--headless is fine here): ... res://tools/art/CaptureMatch.tscn -- --search=<first>,<last>

const PORT := 7104
const CODE := "K7QF2M"
const THEMES := ["glacier", "midnight"]
const SEEDS := [125659, 103884]  # The map of each level
const MAP_SIZE := Vector2i(24, 14)
const ZOOM := 1.4  # The map fills the screen
const DIFFICULTY := 3  # "Medium" is 3 or 4: every kind of tile
const MIN_ALONE := 7  # Fewest moves a player alone needs
const MAX_TOGETHER := 11
const MIN_STOPS := 3  # Moves that end against the other player, by both players
const FRIEND_SKIN := "penguin"
const SIZE := Vector2i(1920, 1080)
const FPS := 60
const ACTIONS := ["ui_up", "ui_right", "ui_down", "ui_left"]
const VECTORS := [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]

var recorder := AudioEffectRecord.new()
var out_dir: String
var _is_recording := false
var _frame_times := []  # Microseconds
var _tasks := []
var _partner_cells := []  # Where the other player's moves of this level end
var _partner_done := 0  # How many of them were seen


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	get_tree().current_scene = null  # The lobby and the level take its place, this node stays
	if args[0].begins_with("--search="):
		_search(args[0].trim_prefix("--search=").split(","))
		return
	var is_friend := args[0] == "--friend"
	out_dir = args[1 if is_friend else 0]
	Settings.path = "user://capture_match_friend.cfg" if is_friend else "user://capture_match.cfg"  # Not the real settings
	if is_friend:
		await _play_friend(str_to_var(FileAccess.get_file_as_string(out_dir.path_join("plan.txt"))))
		return
	Settings._values = Settings.DEFAULTS.duplicate()
	Settings._values.camera_zoom = ZOOM
	LocalizationManager.current_language = "en"
	Engine.max_fps = FPS
	get_window().borderless = true  # With a title bar Windows makes it smaller than the screen
	get_window().size = SIZE
	var levels := []
	for i in THEMES.size():
		var level := _plan_level(int(args[i + 1]) if args.size() > i + 1 else SEEDS[i])
		if level.is_empty():
			push_error("The seed of level %d is not good, see --search" % (i + 1))
			get_tree().quit(1)
			return
		levels.append(level)
	DirAccess.make_dir_recursive_absolute(out_dir.path_join("frames"))
	var plan := FileAccess.open(out_dir.path_join("plan.txt"), FileAccess.WRITE)
	plan.store_string(var_to_str(levels))
	plan.close()
	await _host_match(levels)
	_save()
	get_tree().quit()


#region HOST

func _host_match(levels: Array) -> void:
	ArtPalette.theme_override = THEMES[0]
	var lobby: Control = load(GlobalVariables.start_menu_path).instantiate()
	lobby.preview_status = 1  # Online: no network is used
	lobby.show_friends = true
	lobby.tutorial_done = true
	get_tree().root.add_child.call_deferred(lobby)
	await lobby.ready
	get_tree().current_scene = lobby
	AudioManager.set_master_volume(1.0)
	AudioServer.add_bus_effect(0, recorder)
	await _wait(1.5)  # The lobby fades in
	_start_recording()
	await _wait(1.0)
	lobby.open_sheet("friends")
	lobby.friends_menu._terms_accepted = true  # Not the notice of the first time
	lobby.friends_menu._on_state_changed(FriendsSession.State.IDLE)
	await _wait(0.8)
	for button in lobby.friends_menu._difficulty_buttons:
		if button.get_meta("difficulty") == "medium":
			button.button_pressed = true
	await _wait(0.8)
	var peer := WebSocketMultiplayerPeer.new()
	peer.create_server(PORT)
	FriendsSession.room_code = CODE
	FriendsSession.difficulty = "medium"
	ClientManager.host_friends_room(peer, CODE, "Host", "medium")
	FriendsSession._set_state(FriendsSession.State.HOSTING)
	var room: Room = ServerManager.rooms[CODE]
	room.next_map = {"grid": levels[0].grid, "name": "capture", "id": -1}
	await _wait(2.0)  # Time to read the room code
	var friend_pid := OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://tools/art/CaptureMatch.tscn", "--", "--friend", out_dir])
	for i in levels.size():
		if i > 0:
			while room.next_map.is_empty():  # The game prepares a map of its own: put ours in its place
				await get_tree().process_frame
			room.next_map.grid = levels[i].grid
			ArtPalette.theme_override = THEMES[i]
			LevelManager.option_panel.next_level_button.pressed.emit()
		await _play_level(levels[i], 0)
		var deadline := Time.get_ticks_msec() + 5000
		while not LevelManager.option_panel.is_match_over and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		if not LevelManager.option_panel.has_win:
			push_error("Level %d was not won: the players left the plan" % (i + 1))
			break
		await _wait(4.5)
	OS.kill(friend_pid)

#endregion


#region FRIEND

func _play_friend(levels: Array) -> void:
	var peer := WebSocketMultiplayerPeer.new()
	peer.create_client("ws://localhost:%d" % PORT)
	ClientManager.join_friends_room(peer, CODE)
	for level in levels:
		await _play_level(level, 1)

#endregion


#region PLAYING

func _play_level(level: Dictionary, me: int) -> void:
	"""Makes the moves of one player (0 = host, 1 = friend), each after the moves of the other one it depends on"""
	while MapManager.map_grid_backup != level.grid or LevelManager.player_list.size() < 2:
		await get_tree().process_frame
	_partner_done = 0
	_partner_cells = level.moves.filter(func(move): return move.who != me).map(func(move): return move.cell)
	var player := _player(true)
	if me == 1:
		ServerManager.share_player_skin.rpc_id(1, CODE, FRIEND_SKIN)  # After the one of the lobby: this one counts
	for move in level.moves:
		if move.who != me:
			continue
		while not _is_ready(player) or _partner_done < move.after:
			await get_tree().process_frame
		await _wait(randf_range(0.3, 0.5))
		var event := InputEventAction.new()
		event.action = ACTIONS[move.direction]
		event.pressed = true
		Input.parse_input_event(event)
		var deadline := Time.get_ticks_msec() + 5000
		while player.current_grid_position != move.cell and not player.is_gone and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame


func _process(_delta: float) -> void:
	if _partner_done < _partner_cells.size():
		var partner := _player(false)
		if partner and partner.action_state == PlayerBase.ActionState.IDLE and partner.current_grid_position == _partner_cells[_partner_done]:
			_partner_done += 1


func _player(is_local: bool) -> PlayerOnline:
	for player in LevelManager.player_list:
		if is_instance_valid(player) and player.is_local_player == is_local:
			return player
	return null


func _is_ready(player: PlayerOnline) -> bool:
	var cell := Vector2i(player.current_grid_position)
	return player.should_process_input() and not MapManager.map_grid[cell.y][cell.x] in "1234"  # The belt moves it


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

#endregion


#region PLAN

func _search(limits: PackedStringArray) -> void:
	for map_seed in range(int(limits[0]), int(limits[1]) + 1):
		var level := _plan_level(map_seed)
		if not level.is_empty():
			print("Seed %d: %d moves alone, %d together (* = stop against the other): %s" % [map_seed, level.alone,
				level.moves.size(), " ".join(level.moves.map(func(move): return "HF"[move.who] + "URDL"[move.direction] + ("*" if move.is_stop else "")))])
	get_tree().quit()


func _plan_level(map_seed: int) -> Dictionary:
	"""The generated map and a way to the exit for two, {} unless the winner makes fewer moves than a player alone needs"""
	var positions := [0, 0, 0, 0]
	seed(map_seed)
	var map := MapGeneration.generate_single_map(MAP_SIZE.x, MAP_SIZE.y, DIFFICULTY, positions)
	var alone := MapPathfinding.calculate_min_moves_and_path(map, positions[0], positions[1], positions[2], positions[3], 40).min_moves
	if alone < MIN_ALONE:
		return {}
	var grid := map.map(func(row): return "".join(row))
	var start := Vector2(positions[0], positions[1])
	var moves := _find_moves({"grid": grid, "cells": [start, start], "stops": [0, 0], "moves": []})
	if moves.is_empty() or moves.filter(func(move): return move.who == moves[-1].who).size() >= alone:
		return {}
	for i in moves.size():
		moves[i].after = _moves_to_wait_for(moves, i)
	return {"grid": grid, "alone": alone, "moves": moves}


func _find_moves(start: Dictionary) -> Array:
	"""Breadth-first search on the cells of both players and on how many times each stopped against the other"""
	var states := [start]
	var visited := {}
	for depth in MAX_TOGETHER:
		var next_states := []
		for state in states:
			for who in 2:
				for direction in 4:
					var next := _move(state.grid, state.cells, who, direction)
					var cell: Vector2 = next.cells[who]
					var tile: String = next.grid[cell.y][cell.x]
					if cell == state.cells[who] or tile in "B1234" or next.cells[0] == next.cells[1]:
						continue
					if state.moves.any(func(move): return move.who == who and move.cell == cell):
						continue  # Back and forth: it would look like wasted time
					next.stops = state.stops.duplicate()
					next.stops[who] = mini(next.stops[who] + int(next.is_stop), MIN_STOPS - 1)
					var key := [next.cells, next.stops]
					if visited.has(key):
						continue
					visited[key] = true
					next.moves = state.moves + [{"who": who, "direction": direction, "cell": cell, "is_stop": next.is_stop, "before": state}]
					if tile == "E":
						if next.stops.min() > 0 and next.stops[0] + next.stops[1] >= MIN_STOPS:
							return next.moves
						continue  # Too early: the match would end
					next_states.append(next)
		states = next_states
	return []


func _move(grid: Array, cells: Array, who: int, direction: int) -> Dictionary:
	"""One move with the rules of the server, belts included. is_stop: it ended against the other player"""
	var room := Room.new()
	room.map_grid = grid.duplicate()
	room.players_pos = {who: Vector2(-2, -2), 1 - who: cells[1 - who]}  # As while moving
	var cell: Vector2 = cells[who]
	var vector: Vector2 = VECTORS[direction]
	for push in 10:
		cell = ServerManager.move_player(room, who, vector, cell)
		room.break_ice_tiles(who)
		vector = ServerManager.get_conveyor_push(room, cell)
		if vector == Vector2.ZERO:
			break
	var new_cells := cells.duplicate()
	new_cells[who] = cell
	return {"grid": room.map_grid, "cells": new_cells, "is_stop": room.direction_when_colliding_player.has(who)}


func _moves_to_wait_for(moves: Array, index: int) -> int:
	"""How many moves of the other player must be over before this one: the two may play at the same time only when
	exchanging the order changes nothing"""
	var move: Dictionary = moves[index]
	var count := 0
	var needed := 0
	for other in moves.slice(0, index):
		if other.who == move.who:
			continue
		count += 1
		var cells := [move.before.cells[0], move.before.cells[1]]
		cells[other.who] = other.before.cells[other.who]
		var earlier := _move(other.before.grid, cells, move.who, move.direction)
		cells = other.before.cells.duplicate()
		cells[move.who] = move.cell
		var later := _move(move.before.grid, cells, other.who, other.direction)
		if earlier.cells[move.who] != move.cell or later.cells[other.who] != other.cell or earlier.is_stop or later.is_stop:
			needed = count
	return needed

#endregion


#region RECORDING

func _start_recording() -> void:
	recorder.set_recording_active(true)
	_is_recording = true
	RenderingServer.frame_post_draw.connect(_grab_frame)


func _grab_frame() -> void:
	if not _is_recording:
		return
	_frame_times.append(Time.get_ticks_usec())
	var image := get_tree().root.get_texture().get_image()
	var path := out_dir.path_join("frames/%05d.jpg" % _frame_times.size())
	_tasks.append(WorkerThreadPool.add_task(func(): image.save_jpg(path, 0.95)))


func _save() -> void:
	_is_recording = false
	recorder.get_recording().save_to_wav(out_dir.path_join("match.wav"))
	recorder.set_recording_active(false)
	for task in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	var list := FileAccess.open(out_dir.path_join("frames.txt"), FileAccess.WRITE)
	list.store_line("ffconcat version 1.0")
	for i in _frame_times.size() - 1:
		list.store_line("file frames/%05d.jpg\nduration %.6f" % [i + 1, (_frame_times[i + 1] - _frame_times[i]) / 1e6])
	list.close()
	var seconds: float = (_frame_times[-1] - _frame_times[0]) / 1e6
	print("Recorded %.1f s, %.1f frames per second, %d moves" % [seconds, _frame_times.size() / seconds, LevelManager.current_moves_count])

#endregion
