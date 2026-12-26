class_name PlayerOffline
extends PlayerBase

#region OFFLINE SPECIFIC OVERRIDES

func setup_camera() -> void:
	"""Configure camera for offline player"""
	cam.activate()
	LevelManager.set_end_game_panel(cam.option_panel)

func handle_exit_tile() -> void:
	"""Handle reaching the exit tile"""
	can_move = false
	AudioManager.play_victory()
	play_finale(true)

func on_finale_finished(has_win: bool) -> void:
	LevelManager.handle_end_game(has_win)

#endregion
