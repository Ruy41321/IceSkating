extends Node
# End-to-end test of the online account flow through the real GameAPI, against a running backend,
# then authentication with the real game server (which checks the token on the internal API) and the
# start of a solo Career match there; finally account deletion.
#
# Development stack (backend/README.md), emails read from Mailpit:
#   Godot --headless --path srcs --script res://tests/integration/run_account_flow.gd -- \
#     --api=http://localhost:8080/api/v1/ --ws=ws://localhost:8081 --mailpit=http://localhost:8025
# Production (no Mailpit): an already verified account, password from the environment:
#   ICE_TEST_LOGIN=<user> ICE_TEST_PASSWORD=<password> Godot ... -- --api=registry [--delete-account]
#   ("registry" = resolve the API through the service registry, WebSocket = wss://<host>/ws)
#   The account is deleted at the end only with Mailpit (a fresh one) or --delete-account (a throwaway).
# Exit code 0 = passed. user://settings.cfg is restored at the end.

var failures := 0
var api_url := ""
var ws_url := ""
var mailpit_url := ""
var _settings_backup = null

func _ready() -> void:
	run()

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func wait_for(condition: Callable, timeout: float) -> bool:
	var elapsed = 0.0
	while not condition.call():
		if elapsed >= timeout:
			return false
		await wait(0.1)
		elapsed += 0.1
	return true

func arg(name: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return ""

func http(method: int, url: String, body = null) -> Dictionary:
	var request = HTTPRequest.new()
	add_child(request)
	request.request(url, ["Content-Type: application/json"], method, "" if body == null else JSON.stringify(body))
	var response = await request.request_completed
	request.queue_free()
	return {"code": response[1], "data": JSON.parse_string(response[3].get_string_from_utf8())}

func mail_token(address: String, count: int) -> String:
	"""Token of the newest email to address, once at least `count` emails arrived (Mailpit)"""
	var query = ("to:\"%s\"" % address).uri_encode()
	for i in 50:
		var list = await http(HTTPClient.METHOD_GET, mailpit_url + "/api/v1/search?query=" + query)
		var messages = list.data.get("messages", []) if list.data is Dictionary else []
		if messages.size() >= count:
			var message = await http(HTTPClient.METHOD_GET, mailpit_url + "/api/v1/message/" + messages[0].ID)
			var found = RegEx.create_from_string("[?&]token=([\\w-]+)").search(message.data.Text)
			return found.get_string(1) if found else ""
		await wait(0.2)
	return ""

func setup() -> void:
	# Keep the developer's settings (saved session, registry cache) untouched.
	if FileAccess.file_exists(GameAPI.settings_path):
		_settings_backup = FileAccess.get_file_as_bytes(GameAPI.settings_path)
	# Let GameAPI's own startup (registry lookup, saved session) finish first.
	await wait_for(func(): return not ServiceRegistry._busy, 10.0)
	await wait(0.5)
	GameAPI._clear_session()

	api_url = arg("api")
	mailpit_url = arg("mailpit")
	ws_url = arg("ws")
	if api_url == "registry":
		api_url = await ServiceRegistry.resolve()
	else:
		# Pin the URL: the registry must not move this test to production.
		ServiceRegistry.base_url = api_url
		ServiceRegistry._next_lookup_msec = 1 << 62
	GameAPI.effective_api_base_url = api_url
	if ws_url.is_empty():
		ws_url = ServiceRegistry.websocket_url_for(api_url)
	print("API: ", api_url, "  WebSocket: ", ws_url, "  Mailpit: ", mailpit_url if mailpit_url else "-")

func teardown() -> void:
	GameAPI._clear_session()
	if _settings_backup != null:
		var file = FileAccess.open(GameAPI.settings_path, FileAccess.WRITE)
		file.store_buffer(_settings_backup)
		file.close()

func run() -> void:
	await setup()
	var login := ""
	var password := ""
	if mailpit_url:
		var creds = await run_registration_flow()
		login = creds[0]
		password = creds[1]
	else:
		login = OS.get_environment("ICE_TEST_LOGIN")
		password = OS.get_environment("ICE_TEST_PASSWORD")
		check(not login.is_empty() and not password.is_empty(), "ICE_TEST_LOGIN / ICE_TEST_PASSWORD are set")
	if failures == 0:
		await run_session_and_game_server(login, password)
	if failures == 0 and (mailpit_url or "--delete-account" in OS.get_cmdline_user_args()):
		await run_delete_account(login, password)
	teardown()
	print("ACCOUNT FLOW PASSED" if failures == 0 else "ACCOUNT FLOW FAILED: " + str(failures))
	get_tree().quit(1 if failures > 0 else 0)

func run_registration_flow() -> Array:
	var tag = str(randi() % 1000000)
	var username = "godot" + tag
	var email = "godot" + tag + "@example.test"
	var password = "first password " + tag

	var invalid = await GameAPI.register_user(username, "not-an-email", password, true)
	check(invalid.code == "invalid_email", "invalid email refused (" + invalid.code + ")")

	var refused = await GameAPI.register_user(username, email, password, false)
	check(refused.code == "terms_required" and refused.error == LocalizationManager.get_text("error_terms_required"),
		"registration refused without accepting the terms")
	var reg = await GameAPI.register_user(username, email, password, true)
	check(reg.success and reg.verification_email_sent, "register_user: account created, email sent")
	var dup = await GameAPI.register_user(username, "other" + email, password, true)
	check(dup.code == "username_taken", "duplicate username refused")

	for page in ["eula", "privacy"]:
		var answer = await http(HTTPClient.METHOD_GET, ServiceRegistry.web_page_url(api_url, page))
		check(answer.code == 200, "the backend serves the page /" + page)

	var early = await GameAPI.login_user(username, password)
	check(early.code == "email_not_verified" and not early.error.is_empty(), "login refused until the email is confirmed")

	var resend = await GameAPI.resend_verification_email(username)
	check(resend.success, "resend_verification_email answers success")
	var token = await mail_token(email, 2)
	check(not token.is_empty(), "confirmation email received")
	var verified = await http(HTTPClient.METHOD_POST, api_url + "auth/verify-email", {"token": token})
	check(verified.code == 200, "link redeemed (as the landing page does)")

	var reset = await GameAPI.request_password_reset(email)
	check(reset.success, "request_password_reset answers success")
	var reset_token = await mail_token(email, 3)
	var new_password = "second password " + tag
	var confirmed = await http(HTTPClient.METHOD_POST, api_url + "auth/password-reset/confirm", {"token": reset_token, "newPassword": new_password})
	check(confirmed.code == 200, "password reset through the emailed link")
	var old = await GameAPI.login_user(username, password)
	check(old.code == "invalid_credentials", "old password refused after the reset")
	return [username, new_password]

func run_session_and_game_server(login: String, password: String) -> void:
	var completed := []
	GameAPI.login_completed.connect(func(ok, user, auto): completed.append([ok, user, auto]), CONNECT_ONE_SHOT)
	var result = await GameAPI.login_user(login, password)
	check(result.success, "login_user succeeds (" + str(result.code) + ")")
	check(completed.size() == 1 and completed[0][0] and not completed[0][2], "login_completed emitted (manual login)")
	check(not GameAPI.auth_token.is_empty() and not GameAPI.refresh_token.is_empty(), "access and refresh tokens held")
	check(GameAPI._refresh_timer.time_left > 0, "access token renewal scheduled")
	var saved = ConfigFile.new()
	saved.load(GameAPI.settings_path)
	check(saved.get_value("authentication", "refresh_token", "") == GameAPI.refresh_token, "refresh token saved for auto-login")

	var old_refresh = GameAPI.refresh_token
	var refreshed = await GameAPI.refresh_session()
	check(refreshed.success and GameAPI.refresh_token != old_refresh, "refresh_session rotates the refresh token")

	# Auto-login path at the next start: the saved refresh token opens a new session.
	GameAPI.auth_token = ""
	ClientManager.is_logged_in = false
	var auto := []
	GameAPI.login_completed.connect(func(ok, user, is_auto): auto.append(is_auto), CONNECT_ONE_SHOT)
	await GameAPI.restore_saved_session()
	check(auto == [true] and not GameAPI.auth_token.is_empty(), "restore_saved_session logs in from the saved session")

	var verify = await GameAPI.verify_token(GameAPI.auth_token)
	check(verify.success and verify.data.get("valid", false), "verify_token: access token valid")
	var user = GameAPI.convert_user_data_to_integers(verify.data.get("user", {}))
	check(user.get("id") is int and user.get("rank") is int, "user data converted to integers")

	# The game server verifies the same access token on the API's internal listener.
	ClientManager.set_script(load("res://tests/integration/stub_client_manager.gd"))
	ClientManager.user_data = user
	ClientManager.is_logged_in = true
	var peer = WebSocketMultiplayerPeer.new()
	check(peer.create_client(ws_url) == OK, "WebSocket client created for " + ws_url)
	multiplayer.multiplayer_peer = peer
	# connection_established (inherited handler) sends authenticate_peer(auth_token, username)
	var answered = await wait_for(func(): return ClientManager.find_event("auth_ok") != null or ClientManager.find_event("auth_failed") != null, 20.0)
	var auth_ok = ClientManager.find_event("auth_ok")
	check(answered and auth_ok != null, "game server authenticated the peer through the API" + ("" if auth_ok else " (" + str(ClientManager.find_event("auth_failed")) + ")"))
	if auth_ok:
		check(auth_ok[1].get("username", "") == user.username, "game server sees the right account")
		# Solo Career, as the Online menu asks for it. A server built from other sources fails Godot's RPC
		# checksum here and never answers: the client then waits forever
		ServerManager.join_room.rpc_id(1, "single_player")
		var started = await wait_for(func(): return ClientManager.find_event("start_game") != null, 30.0)
		var start = ClientManager.find_event("start_game")
		check(started and start[1] is Array and not start[1].is_empty() and start[2] == [ClientManager.my_peer_id],
			"solo Career match started on the game server" + ("" if started else " (events: " + str(ClientManager.events) + ")"))
	multiplayer.multiplayer_peer = null
	ClientManager.reset_variables()

	var refresh_before_logout = GameAPI.refresh_token
	GameAPI.logout()
	await wait(1.0)
	GameAPI.refresh_token = refresh_before_logout
	var after = await GameAPI.refresh_session()
	check(after.code == "invalid_token", "logout revoked the session")

func run_delete_account(login: String, password: String) -> void:
	var result = await GameAPI.login_user(login, password)
	check(result.success, "logged in again before deleting")
	var refused = await GameAPI.delete_account("wrong password")
	check(refused.code == "invalid_credentials" and not GameAPI.auth_token.is_empty(), "delete_account refuses a wrong password")
	var refresh_before = GameAPI.refresh_token
	var deleted = await GameAPI.delete_account(password)
	check(deleted.success and GameAPI.auth_token.is_empty() and not ClientManager.is_logged_in, "delete_account deletes and logs out locally")
	GameAPI.refresh_token = refresh_before
	check((await GameAPI.refresh_session()).code == "invalid_token", "the session died with the account")
	GameAPI.refresh_token = ""
	check((await GameAPI.login_user(login, password)).code == "invalid_credentials", "the account is gone")
