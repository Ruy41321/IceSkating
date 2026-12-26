extends RefCounted
# How a level ends for a player (PlayerFinale): hole, stairs, the panel that waits for them, the lobby's skater starting again. Run through
# tests/run_tests.gd.

const GRID := ["MMMMM", "MIGBM", "MGGEM", "MMMMM"]

var failures := 0
var results := []


func run() -> int:
	var tree: SceneTree = Engine.get_main_loop()
	MapManager.set_map_grid(GRID.duplicate())
	var map: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	tree.root.add_child(map)
	map.build(GRID.duplicate())
	var player: PlayerBase = load(GlobalVariables.player_offline_path).instantiate()
	player.get_node("PlayerCam").free()
	player.set_script(LobbySkater)
	player.tilemap = map
	tree.root.add_child(player)
	player.finale.finished.connect(func(has_win): results.append(has_win))
	var body: Node2D = player.get_node("Body")
	var panel := OptionPanel.new()
	tree.root.add_child(panel)

	for has_win in [false, true]:
		player.reset_on(GRID, Vector2i(3, 2 if has_win else 1))
		results.clear()
		player.handle_special_tiles()
		check(player.finale.is_playing() and not player.should_process_input(), "the finale begins and the player obeys no more")
		await tree.create_timer(0.3).timeout
		check(body.visible and results.is_empty(), "still in sight after 0.3 s")
		check((player.get_node("Body/Sprite2D").position.y > 5) if not has_win else body.position.y < -5, "sinking or climbing")
		if has_win:
			panel.display_end_game(true)
			check(panel.is_match_over and not panel.is_open() and GlobalVariables.is_option_panel_open, "the panel waits, nobody moves")
		await tree.create_timer(1.3).timeout
		check(results == [has_win] and not body.visible and not player.finale.is_playing(), "over once, out of sight")
	check(panel.is_open(), "then the panel opens")
	player.handle_special_tiles()
	await tree.create_timer(0.2).timeout
	player.reset_on(GRID, Vector2i(1, 1))
	check(body.visible and body.scale == Vector2.ONE and body.position == Vector2.ZERO and body.modulate.a == 1.0
		and player.get_node("Body/Sprite2D").material == null and not player.is_gone, "the skater of the lobby starts again as new")

	panel.free()
	check(not GlobalVariables.is_option_panel_open, "leaving the level frees the input")
	player.free()
	map.free()
	return failures


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("FAILED: " + what)
		print("FAILED: ", what)
