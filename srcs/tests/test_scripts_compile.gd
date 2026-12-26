extends RefCounted
# Smoke test: every project script (outside tests/) compiles. Run through tests/run_tests.gd.

var failures := 0

func run() -> int:
	check_dir("res://")
	return failures

func check_dir(path: String) -> void:
	for dir in DirAccess.get_directories_at(path):
		if not dir.begins_with(".") and path + dir != "res://tests":
			check_dir(path + dir + "/")
	for file in DirAccess.get_files_at(path):
		if file.ends_with(".gd"):
			var script = load(path + file)
			if script == null or not script.can_instantiate():
				failures += 1
				print("  FAIL: does not compile: ", path + file)
