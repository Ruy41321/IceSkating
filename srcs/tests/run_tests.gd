extends SceneTree
# Headless test runner: runs every res://tests/test_*.gd (each one has `func run() -> int`
# returning its number of failures; it may await). Exit code 0 = all passed. A script error (a test that does not compile
# or stops halfway) is a failure too: Godot only logs it and run() would return 0.
# Run from the repository root:
#   godot --headless --path srcs --script res://tests/run_tests.gd
# Only some of them: add  -- test_lobby.gd,test_leaderboard.gd
# Test scripts are loaded on the first frame, after the autoloads exist, because the code under test uses them.

class ScriptErrors extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1


func _initialize() -> void:
	process_frame.connect(run_all, CONNECT_ONE_SHOT)  # Once: _process would start a new run every frame while a test awaits

func run_all() -> void:
	var total_failures := 0
	var script_errors := ScriptErrors.new()
	OS.add_logger(script_errors)
	var arguments := OS.get_cmdline_user_args()
	var only: Array = arguments[0].split(",") if not arguments.is_empty() else []
	for file in DirAccess.get_files_at("res://tests"):
		if file.begins_with("test_") and file.ends_with(".gd") and (only.is_empty() or file in only):
			script_errors.count = 0
			var test: GDScript = load("res://tests/" + file)
			var result: Variant = await test.new().run() if test and test.can_instantiate() else null
			var failures: int = script_errors.count + (result if result is int else 1)  # Not an int: it never got to its return
			print(file, ": ", "OK" if failures == 0 else "FAILED (" + str(failures) + ")")
			total_failures += failures
	print("ALL TESTS PASSED" if total_failures == 0 else "TESTS FAILED: " + str(total_failures))
	quit(1 if total_failures > 0 else 0)
