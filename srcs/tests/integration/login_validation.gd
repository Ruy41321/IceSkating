extends Node
# Integration test for the login on the dedicated server with accounts (the API is replaced by fake_api.gd):
# the server tells its protocol version, and a player who leaves while their token is being checked does not
# keep their username busy.
#   godot --headless --path srcs --script res://tests/integration/run_login_validation.gd
# Exit code 0 = passed.

const PORT = 7104
const NAME = "Tester"

var failures := 0
var packets: Array = []

func _ready() -> void:
	var server = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/integration/local_server.gd", "--", "--port=%d" % PORT, "--fake-api"])
	ClientManager.set_script(load("res://tests/integration/stub_client_manager.gd"))
	ClientManager.user_data = {"username": NAME}
	GameAPI.auth_token = "token-" + NAME
	multiplayer.peer_packet.connect(func(_id, packet): packets.append(packet.get_string_from_utf8()))
	await run()
	OS.kill(server)
	print("LOGIN VALIDATION TEST: ", "OK" if failures == 0 else "FAILED (" + str(failures) + ")")
	get_tree().quit(1 if failures > 0 else 0)

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func wait_for(condition: Callable, timeout: float) -> bool:
	var deadline = Time.get_ticks_msec() + int(timeout * 1000)
	while not condition.call():
		if Time.get_ticks_msec() >= deadline:
			return false
		await get_tree().process_frame
	return true

func open_connection() -> bool:
	"""True once the server has accepted the connection: ClientManager has sent the token at that moment"""
	ClientManager.connection_success = false
	var peer = WebSocketMultiplayerPeer.new()
	peer.create_client("ws://localhost:%d/ws" % PORT)
	multiplayer.multiplayer_peer = peer
	return await wait_for(func(): return ClientManager.connection_success, 3.0)

func run() -> void:
	var connected = false
	for attempt in 5:  # The server takes a moment to start
		connected = connected or await open_connection()
	check(connected, "connected")
	check(packets.has("%s%d" % [ServerManager.VERSION_PACKET_PREFIX, ServerManager.PROTOCOL_VERSION]), "the server told its version: " + str(packets))
	await get_tree().create_timer(0.3).timeout
	multiplayer.multiplayer_peer.close()  # Gone before the token check ends (1 s)
	await get_tree().create_timer(1.5).timeout
	ClientManager.events.clear()
	await open_connection()
	check(await wait_for(func(): return ClientManager.find_event("auth_ok") != null, 5.0), "the username is free after leaving during the login: " + str(ClientManager.events))
