extends RefCounted
# Tests for Room (S3) and ServerManager.move_player (S1). Run through tests/run_tests.gd.

var failures := 0

func test_pack_grid() -> void:
	var grid := ["MMMMM", "MIGEM", "MMMMM"]
	check(Room.unpack_grid(Room.pack_grid(grid)) == grid, "packed grid round trip")
	# A real hard map (the biggest, up to 55x55) must fit an EOS P2P packet (~1170 bytes) once packed,
	# with room for the other start_game arguments (measured: 650-760 bytes)
	var map: Dictionary = await MapManager.generate_local_map("5")
	var big: Array = map.grid
	var packed := Room.pack_grid(big)
	check(packed.size() < 1000 and Room.unpack_grid(packed) == big,
		"a %dx%d hard map fits an EOS P2P packet once packed (%d bytes)" % [big[0].length(), big.size(), packed.size()])

func run() -> int:
	await test_pack_grid()
	test_room_is_freed()
	test_spawn_position()
	test_move_player_always_terminates()
	return failures

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", message)

func make_room() -> Room:
	var room = Room.new()
	room.map_grid = ["MMMMMM", "MGGGGM", "MGIGEM", "MMMMMM"]
	return room

func test_room_is_freed() -> void:
	var rooms = {"ABC123": make_room()}
	var ref = weakref(rooms["ABC123"])
	rooms.erase("ABC123")
	check(ref.get_ref() == null, "Room must be freed when removed from the rooms dictionary")

func test_spawn_position() -> void:
	check(make_room().get_spawn_position() == Vector2i(2, 2), "spawn must be the 'I' tile")
	var no_spawn = Room.new()
	no_spawn.map_grid = ["MMM", "MGM", "MMM"]
	check(no_spawn.get_spawn_position() == Vector2i(-1, -1), "missing spawn must be (-1, -1)")

func test_move_player_always_terminates() -> void:
	var room = make_room()
	room.players_pos = {}  # The mover is not on the grid while moving: the old code looped forever here
	for direction in [Vector2.ZERO, Vector2(5, 0), Vector2(1, 1)]:
		ServerManager.move_player(room, 7, direction, Vector2(1, 1))  # Must return (starts on ice)
	check(ServerManager.move_player(room, 7, Vector2.RIGHT, Vector2(2, 2)) == Vector2(4, 2), "right from the spawn must stop on the exit")
	check(ServerManager.move_player(room, 7, Vector2.UP, Vector2(2, 2)) == Vector2(2, 1), "up must stop before the wall")
