extends SceneTree
# Runs login_validation.gd once the autoloads exist.

func _initialize() -> void:
	process_frame.connect(func(): root.add_child(load("res://tests/integration/login_validation.gd").new()), CONNECT_ONE_SHOT)
