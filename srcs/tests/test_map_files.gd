extends RefCounted
# .map files: a generated file is read back as it was saved, its header lists the terrain that difficulty really has,
# and the files written before the header was translated from Italian still open.

const PATH := "user://maps/test_map_files.map"
const OLD_FILE := """# Mappa generata con difficolta: 3
# Terreni: M=Muro, G=Ghiaccio, T=Terreno normale, I=Ingresso, E=Uscita, D=Ghiaccio fragile (si rompe dopo 1 passaggio), B=Buco (mortale)
# Mosse minime richieste (cambi direzione): 1
# Mosse totali nella sequenza: 1
# Sequenza completa: DESTRA
width=5
height=3
difficulty=3
min_moves=1
total_moves=1

MMMMM
MIGEM
MMMMM
"""

var failures := 0

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func run() -> int:
	for difficulty in range(1, 5):
		check(Map_gen.new().generate_map_sync("test_map_files", str(difficulty)) == 0, "difficulty %d: generated" % difficulty)
		var data: Dictionary = MapManager.get_map_data(PATH)
		var config := Map_gen.get_difficulty_config(difficulty)
		check(MapManager.is_valid_map(PATH) and data.difficulty == difficulty and data.min_moves >= config.min_moves and data.min_moves <= config.max_moves,
			"difficulty %d: read back" % difficulty)
		check(data.grid.size() == data.height and data.grid.all(func(row): return row.length() == data.width)
			and data.width >= config.min_size and data.width <= config.max_size, "difficulty %d: %d x %d" % [difficulty, data.width, data.height])
		var header := FileAccess.get_file_as_string(PATH).split("\n")[1]
		var grid := "".join(data.grid)
		check(header.contains("1234=") == (difficulty >= 3) and header.contains("B=Hole") == (difficulty >= 4), "difficulty %d: header %s" % [difficulty, header])
		check(header.contains("1234=") or not (grid.contains("1") or grid.contains("2")), "difficulty %d: no conveyor belt missing from the header" % difficulty)
		check(header.contains("B=Hole") or not grid.contains("B"), "difficulty %d: no hole missing from the header" % difficulty)

	check(await Map_gen.new().generate_map("test_map_files", "1") == 0, "generated without a thread")
	check(Map_gen.new().generate_map_sync("test_map_files", "6") == -1 and await Map_gen.new().generate_map("test_map_files", "0") == -1, "unknown difficulty refused")

	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(OLD_FILE)
	file.close()
	var old: Dictionary = MapManager.get_map_data(PATH)
	check(MapManager.is_valid_map(PATH) and old.grid == ["MMMMM", "MIGEM", "MMMMM"] and old.min_moves == 1 and old.difficulty == 3, "a file with the old Italian header still opens")
	DirAccess.remove_absolute(PATH)
	return failures
