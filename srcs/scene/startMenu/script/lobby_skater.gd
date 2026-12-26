class_name LobbySkater
extends PlayerBase
# The skater on the lobby's rink: the real player (same movement rules as the levels) used as a small
# tutorial. Reports what happened after each move so the lobby can show a hint; the lobby respawns it
# after a hole or the exit. Built from PlayerOffline.tscn with its camera removed (see start_menu.gd).

signal rink_event(kind: String)  # "slide", "snow", "belt", "fragile", "hole", "exit"
signal finished  # Fell in a hole or left through the exit: respawn

var input_enabled: Callable = func(): return true  # The lobby turns input off while a panel is open
var _broke_ice := false


func reset_on(grid: Array, cell: Vector2i) -> void:
	"""(Re)start on cell of a fresh copy of the rink"""
	map_grid = grid.duplicate()
	ice_to_break.clear()
	current_grid_position = Vector2(cell)
	final_grid_position = Vector2(cell)
	position = tilemap.map_to_local(cell)
	action_state = ActionState.IDLE
	move_direction = MoveDirection.NONE
	current_animation_direction = MoveDirection.DOWN
	can_move = true
	if is_node_ready():
		collision.disabled = false
		is_gone = false
		finale.reset()


func should_process_input() -> bool:
	return super() and input_enabled.call()


func process_ice_breaking() -> void:
	_broke_ice = not ice_to_break.is_empty()
	super()


func handle_special_tiles() -> void:
	var tile: String = map_grid[current_grid_position.y][current_grid_position.x]
	if tile == "B" or tile == "E":
		rink_event.emit("hole" if tile == "B" else "exit")
	elif _broke_ice:
		rink_event.emit("fragile")
	elif tile in ["1", "2", "3", "4"]:
		rink_event.emit("belt")
	elif tile == "T":
		rink_event.emit("snow")
	elif tile in ["G", "D"]:
		rink_event.emit("slide")
	_broke_ice = false
	super()


func handle_exit_tile() -> void:
	can_move = false
	AudioManager.play_sound("victory", 0.0, 1.0, 0)
	play_finale(true)


func on_finale_finished(_has_win: bool) -> void:
	finished.emit()
