extends SceneTree
# Launcher for account_flow.gd: the test node is created on the first frame, after the autoloads it
# uses exist (a SceneTree script is compiled before them).

func _initialize() -> void:
	process_frame.connect(func(): root.add_child(load("res://tests/integration/account_flow.gd").new()), CONNECT_ONE_SHOT)
