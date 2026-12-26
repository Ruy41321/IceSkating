extends SceneTree
# Starts a local dedicated server (use_local_server: no API/DB) for the integration test.
# Usage: ... --script res://tests/integration/local_server.gd -- --port=7101 [--fake-api]
# --fake-api: accounts are checked, by fake_api.gd instead of the real API (login_validation.gd).
# Autoloads are reached through root because a SceneTree script is compiled before they exist.

func _initialize() -> void:
	var port = 7101
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = int(arg.trim_prefix("--port="))
	process_frame.connect(func():
		var fake_api = "--fake-api" in OS.get_cmdline_user_args()
		if fake_api:
			root.get_node("GameAPI").set_script(load("res://tests/integration/fake_api.gd"))
		root.get_node("LevelManager").use_local_server = not fake_api
		var server_manager = root.get_node("ServerManager")
		server_manager.SERVER_PORT = port
		server_manager.start_dedicated_server(), CONNECT_ONE_SHOT)
