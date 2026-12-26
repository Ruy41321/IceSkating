class_name LevelOnline
extends Node2D

#region SCENE REFERENCES

@onready var tilemap: LevelTileMap = $BaseTileMap

#endregion

#region CONFIGURATION

var player_path: String = GlobalVariables.player_online_path
var player_spawn_position: Vector2i = Vector2i(-1, -1)

#endregion

#region INITIALIZATION

func _ready() -> void:
	"""Initialize the multiplayer level"""
	# Start background music for level
	AudioManager.play_background_music("level")
	
	LevelManager.current_moves_count = 0
	player_spawn_position = tilemap.build(MapManager.get_map_grid())
	spawn_player(player_spawn_position)

#endregion

#region PLAYER SPAWNING

func spawn_player(new_player_spawn_pos: Vector2i, player_id: int = ClientManager.my_peer_id) -> void:
	"""
	Spawn a player at the specified position.
	
	Args:
		new_player_spawn_pos: Grid position where player should spawn
		player_id: ID of the player to spawn
	"""
	if not validate_spawn_position(new_player_spawn_pos):
		return
		
	var player_instance = create_player_instance()
	if player_instance == null:
		return
		
	setup_multiplayer_player_instance(player_instance, new_player_spawn_pos, player_id)
	add_child(player_instance)
	
	LevelManager.player_list.append(player_instance)
	
	if player_instance.my_id == ClientManager.my_peer_id:
		ClientManager.notify_player_spawn()
		player_instance.cam.play_intro()
	apply_skins()
	
	GlobalVariables.d_debug("Player spawned at grid position: " + str(new_player_spawn_pos) + " (world: " + str(player_instance.position) + ")", "PLAYER_MANAGEMENT")

func restore_players(positions: Dictionary) -> void:
	"""Friends mode, after a reconnection: every player where the server has them (peer id -> grid position)"""
	for player_id in positions:
		if not LevelManager.player_list.any(func(player): return player.my_id == player_id):
			spawn_player(player_spawn_position, player_id)
	var local_player: PlayerOnline = null
	var partner: PlayerOnline = null
	for player in LevelManager.player_list:
		player.restore(positions.get(player.my_id, Vector2(player_spawn_position)))
		if player.is_local_player:
			local_player = player
		else:
			partner = player
	if local_player.has_fallen and partner and not partner.has_fallen:
		local_player.cam.deactivate()
		partner.cam.activate()

func apply_skins() -> void:
	"""Each player wears their lobby skin; with the same skin twice the higher peer id gets the second style"""
	var players := LevelManager.player_list.filter(func(player): return is_instance_valid(player))
	var skins := {}
	for player in players:
		skins[player.my_id] = PlayerSkins.selected() if player.is_local_player else ClientManager.peer_skins.get(player.my_id, PlayerSkins.DEFAULT)
	var styles := PlayerSkins.styles_for(skins)
	for player in players:
		player.set_skin(skins[player.my_id], styles[player.my_id])

func validate_spawn_position(spawn_pos: Vector2i) -> bool:
	"""Validate that the spawn position is valid"""
	if spawn_pos == Vector2i(-1, -1):
		GlobalVariables.d_error("Error: player spawn position not found!", "PLAYER_MANAGEMENT")
		return false
	return true

func create_player_instance() -> Node:
	"""Create player instance from scene"""
	var player_scene = load(player_path)
	if player_scene == null:
		GlobalVariables.d_error("Error: cannot load player scene from " + str(player_path), "PLAYER_MANAGEMENT")
		return null
		
	return player_scene.instantiate()

func setup_multiplayer_player_instance(player_instance: Node, spawn_pos: Vector2i, player_id: int) -> void:
	"""Setup multiplayer player instance with position and properties"""
	var world_position = tilemap.map_to_local(spawn_pos)
	player_instance.position = world_position
	player_instance.current_grid_position = spawn_pos
	player_instance.grid_position_for_collision = spawn_pos
	player_instance.my_id = player_id
	player_instance.tilemap = tilemap
	
	if player_id == ClientManager.my_peer_id:
		player_instance.is_local_player = true

#endregion
