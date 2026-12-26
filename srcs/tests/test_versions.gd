extends RefCounted
# Version checks between client and dedicated server and between two friends. Run through tests/run_tests.gd.

# Every RPC between ServerManager and ClientManager / LevelManager, with its number of parameters. If this
# test fails because you changed them: bump ServerManager.PROTOCOL_VERSION and FriendsSession.PROTOCOL_VERSION,
# update the two lines below, and redeploy the game server with the new client.
const RPC_VERSION = 1
const RPC_HASH = 802861071

var failures := 0

func run() -> int:
	test_rpc_changes_bump_the_version()
	test_server_version_packet()
	test_friend_version()
	return failures

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", message)

func test_rpc_changes_bump_the_version() -> void:
	var signatures := []
	for path in ["server_manager", "client_manager", "level_manager"]:
		var script: Script = load("res://global_script/" + path + ".gd")
		var rpcs: Dictionary = script.get_rpc_config()
		for method in script.get_script_method_list():
			if rpcs.has(StringName(method.name)):
				signatures.append("%s.%s/%d" % [path, method.name, method.args.size()])
	signatures.sort()
	check(signatures.size() > 20, "RPCs found: " + str(signatures.size()))
	var current := hash("\n".join(signatures))
	check(current == RPC_HASH and ServerManager.PROTOCOL_VERSION == RPC_VERSION,
		"the RPCs or the version changed: see the note at the top of this test (hash %d, version %d)" % [current, ServerManager.PROTOCOL_VERSION])

func test_server_version_packet() -> void:
	var tree: SceneTree = Engine.get_main_loop()
	var label := Label.new()
	tree.root.add_child(label)
	ClientManager.connection_status_label = label
	var receive = func(text: String, sender: int = 1) -> String:
		label.text = ""
		ClientManager._on_peer_packet(sender, text.to_utf8_buffer())
		await tree.process_frame  # The answer is deferred
		return label.text
	var prefix: String = ServerManager.VERSION_PACKET_PREFIX
	var mine: int = ServerManager.PROTOCOL_VERSION
	check(await receive.call(prefix + str(mine)) == "", "same version: nothing happens")
	check(await receive.call(prefix + str(mine + 1)) == LocalizationManager.get_text("connection_game_outdated"), "newer server: update the game")
	check(await receive.call(prefix + str(mine - 1)) == LocalizationManager.get_text("connection_server_outdated"), "older server: try later")
	check(await receive.call("something else") == "" and await receive.call(prefix + "99", 5) == "", "other packets ignored")
	ClientManager.connection_status_label = null
	label.free()

func test_friend_version() -> void:
	var mine := int(FriendsSession.PROTOCOL_VERSION)
	check(FriendsSession.version_error_key(str(mine + 1)) == "friends_error_version_mine", "newer friend: update mine")
	check(FriendsSession.version_error_key(str(mine - 1)) == "friends_error_version_friend", "older friend: they update")
