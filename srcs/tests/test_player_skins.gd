extends RefCounted
# Player skins: every skin has both colour styles, and the style rule for co-op matches. Run through tests/run_tests.gd.

var failures := 0

func run() -> int:
	for skin in PlayerSkins.SKINS:
		for style in [1, 2]:
			var sprite := Sprite2D.new()
			sprite.hframes = PlayerSkins.FRAMES
			PlayerSkins.dress(sprite, skin, style)
			check(sprite.texture.get_width() == sprite.texture.get_height() * PlayerSkins.FRAMES,
				"skin %s style %d has the 18-frame sheet" % [skin, style])
			check(sprite.texture.get_width() <= 4096, "skin %s style %d fits the textures of old phones" % [skin, style])
			check(is_equal_approx(sprite.get_rect().size.x * sprite.scale.x, PlayerSkins.SIZE), "skin %s style %d has the right size" % [skin, style])
			sprite.free()
		check(SkinMenu.preview(skin).region.size.x == PlayerSkins.texture(skin).get_height(), "%s preview shows one frame" % skin)
		check(LocalizationManager.get_text("skin_" + skin) != "skin_" + skin, "skin %s has a name" % skin)
	for path in [GlobalVariables.player_offline_path, "res://scene/player/playerOnline/PlayerOnline.tscn"]:
		var player: Node = load(path).instantiate()
		var animations: AnimationPlayer = player.get_node("AnimationPlayer")
		for animation_name in animations.get_animation_list():
			var animation := animations.get_animation(animation_name)
			for track in animation.get_track_count():
				var target := animation.track_get_path(track)
				var node := player.get_node_or_null(NodePath(target.get_concatenated_names()))
				check(node != null and node.get_indexed(NodePath(target.get_concatenated_subnames())) != null,
					"%s: animation %s moves %s" % [path.get_file(), animation_name, target])
		player.free()
	check(PlayerSkins.styles_for({5: "kid", 9: "penguin"}) == {5: 1, 9: 1}, "different skins keep the base style")
	check(PlayerSkins.styles_for({9: "yeti", 5: "yeti"}) == {5: 1, 9: 2}, "same skin: higher peer id gets style 2")
	check(PlayerSkins.styles_for({1: "kid"}) == {1: 1}, "solo player keeps the base style")
	check(not PlayerSkins.is_valid("dragon") and PlayerSkins.texture("dragon") == PlayerSkins.texture(PlayerSkins.DEFAULT),
		"unknown skins fall back to the default one")
	# A partner with a newer game may wear a skin this version does not have
	var skins_before := ClientManager.peer_skins
	ClientManager.peer_skins = {}
	ClientManager.receive_player_skin(7, "dragon")
	check(ClientManager.peer_skins == {7: PlayerSkins.DEFAULT}, "an unknown skin of the partner becomes the default one")
	ClientManager.peer_skins = skins_before
	return failures

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)
