extends RefCounted
# Persistent login: after a login the game remembers the user across restarts until they log out.
# GameAPI talks to a small fake API (a local TCP server answering auth/refresh like the real one, with
# rotating refresh tokens) and keeps its session in a temporary settings file. A "restart" is simulated by
# wiping GameAPI's and ClientManager's memory and restoring from the file, as the game does at startup.
# Run through tests/run_tests.gd.

const SETTINGS := "user://test_persistent_login.cfg"

var failures := 0
var tree: SceneTree
var api: FakeApi
var completed: Array = []  # login_completed emissions: [success, is_auto_login]


func run() -> int:
	tree = Engine.get_main_loop()
	var deadline := Time.get_ticks_msec() + 30000
	while not GameAPI.startup_done and Time.get_ticks_msec() < deadline:
		await tree.process_frame  # Let the game's own startup restore finish first
	var saved := [GameAPI.settings_path, ServiceRegistry.base_url, ServiceRegistry._next_lookup_msec,
		GameAPI.effective_api_base_url, GameAPI.auth_token, GameAPI.refresh_token, GameAPI.access_token_expires_at,
		ClientManager.is_logged_in, ClientManager.user_data]

	api = FakeApi.new()
	tree.root.add_child(api)
	GameAPI.settings_path = SETTINGS
	ServiceRegistry._next_lookup_msec = 1 << 62  # No registry lookups: the URL below stays
	_use_url(api.url)
	var on_completed := func(success, _user, is_auto): completed.append([success, is_auto])
	GameAPI.login_completed.connect(on_completed)

	# A session saved by an earlier run (the user logged in and closed the game)
	DirAccess.remove_absolute(SETTINGS)
	_write_token(api.issue())
	await _restart()
	check(ClientManager.is_logged_in and ClientManager.user_data.get("username") == "luigi",
		"startup: logged in from the saved session, with nothing but GameAPI listening (no account panel)")
	check(completed == [[true, true]], "startup: login_completed emitted once as auto-login (got %s)" % [completed])
	check(_read_token() == GameAPI.refresh_token and api.is_live(_read_token()), "the rotated refresh token is saved")

	await _restart()
	check(ClientManager.is_logged_in, "second restart: still logged in")

	# The character is sent when the account has another one, and only to servers that know about it
	await _wait_until(func(): return not api.skins.is_empty())
	check(api.skins.is_empty(), "older server: the character is not sent")
	api.user_skin = null
	await _restart()
	await _wait_until(func(): return ClientManager.user_data.get("skin") != null)
	check(api.skins == [PlayerSkins.selected()] and ClientManager.user_data.skin == PlayerSkins.selected(), "sent at login: %s" % [api.skins])
	await _restart()
	await GameAPI.sync_skin()
	check(api.skins.size() == 1, "not again while it is the same")

	# The own place in the leaderboard comes as integers; the token goes with the request
	var board: Dictionary = await GameAPI.get_leaderboard(5)
	check(board.success and board.me == {"position": 2, "score": 3, "next": {"username": "a", "score": 5}} and board.me.next.score is int, "own place: %s" % [board.get("me")])

	# Expired access token (e.g. the phone app was suspended): renewed before it is used
	GameAPI.access_token_expires_at = Time.get_unix_time_from_system() - 5
	var old_access := GameAPI.auth_token
	check(await GameAPI.ensure_fresh_token() and GameAPI.auth_token != old_access, "expired access token renewed before use")

	# Backend unreachable at startup: the session is kept and restored once the backend answers
	_use_url("http://127.0.0.1:9/api/v1/")  # Nothing listens on the discard port
	completed.clear()
	await _restart()
	check(not ClientManager.is_logged_in and _read_token() != "" and GameAPI.has_saved_session(),
		"offline startup: not logged in yet, but the saved session is kept")
	check(not GameAPI._refresh_timer.is_stopped(), "offline startup: a retry is scheduled")
	_use_url(api.url)
	await GameAPI._on_refresh_timer_timeout()  # The retry fires
	check(ClientManager.is_logged_in and completed == [[true, true]], "backend back: auto-login completes (got %s)" % [completed])

	# A network error while refreshing the profile must not log the user out
	_use_url("http://127.0.0.1:9/api/v1/")
	GameAPI.access_token_expires_at = Time.get_unix_time_from_system() + 600
	await ClientManager.update_user_data()
	check(ClientManager.is_logged_in and _read_token() != "", "profile refresh failing for network reasons keeps the session")
	_use_url(api.url)

	# Revoked on the server (password reset, logout elsewhere): forgotten
	api.revoke_all()
	await _restart()
	check(not ClientManager.is_logged_in and _read_token() == "" and not GameAPI.has_saved_session(), "revoked session: logged out and forgotten")

	# Logging out on purpose forgets the session
	_write_token(api.issue())
	await _restart()
	GameAPI.logout()
	check(not ClientManager.is_logged_in and _read_token() == "", "logout clears the saved session")
	await _restart()
	check(not ClientManager.is_logged_in, "after logout a restart does not log back in")

	GameAPI.login_completed.disconnect(on_completed)
	GameAPI._refresh_timer.stop()
	api.queue_free()
	DirAccess.remove_absolute(SETTINGS)
	GameAPI.settings_path = saved[0]
	ServiceRegistry.base_url = saved[1]
	ServiceRegistry._next_lookup_msec = saved[2]
	GameAPI.effective_api_base_url = saved[3]
	GameAPI.auth_token = saved[4]
	GameAPI.refresh_token = saved[5]
	GameAPI.access_token_expires_at = saved[6]
	ClientManager.is_logged_in = saved[7]
	ClientManager.user_data = saved[8]
	return failures


func _restart() -> void:
	"""What a fresh launch has: nothing in memory, the settings file on disk"""
	GameAPI.auth_token = ""
	GameAPI.refresh_token = ""
	GameAPI.access_token_expires_at = 0.0
	GameAPI._refresh_timer.stop()
	ClientManager.is_logged_in = false
	ClientManager.user_data = {}
	await GameAPI.restore_saved_session()


func _wait_until(condition: Callable) -> void:
	"""At most half a second"""
	var deadline := Time.get_ticks_msec() + 500
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await tree.process_frame


func _use_url(url: String) -> void:
	ServiceRegistry.base_url = url
	GameAPI.effective_api_base_url = url


func _write_token(token: String) -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS)
	config.set_value("authentication", "refresh_token", token)
	config.save(SETTINGS)


func _read_token() -> String:
	var config := ConfigFile.new()
	config.load(SETTINGS)
	return config.get_value("authentication", "refresh_token", "")


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)


class FakeApi extends Node:
	## Answers POST /api/v1/auth/refresh and /auth/logout like the real API: refresh tokens are single-use
	## and rotate on every refresh; unknown or revoked tokens get 401 {code: "invalid_token"}.
	var url := ""
	var _server := TCPServer.new()
	var _clients: Array = []  # [StreamPeerTCP, received bytes]
	var _live: Dictionary = {}  # refresh token -> true
	var _counter := 0
	var user_skin: Variant = "none"  # "none": an older server, which does not send the field
	var skins: Array = []  # Received from the game

	func _init() -> void:
		for port in range(47800, 47900):
			if _server.listen(port, "127.0.0.1") == OK:
				url = "http://127.0.0.1:%d/api/v1/" % port
				break

	func issue() -> String:
		_counter += 1
		var token := "refresh-token-%d-%d" % [_counter, randi()]
		_live[token] = true
		return token

	func is_live(token: String) -> bool:
		return _live.has(token)

	func revoke_all() -> void:
		_live.clear()

	func _process(_delta: float) -> void:
		while _server.is_connection_available():
			_clients.append([_server.take_connection(), PackedByteArray()])
		for client in _clients.duplicate():
			var peer: StreamPeerTCP = client[0]
			peer.poll()
			if peer.get_available_bytes() > 0:
				client[1].append_array(peer.get_data(peer.get_available_bytes())[1])
			var text: String = client[1].get_string_from_utf8()
			var split := text.find("\r\n\r\n")
			if split < 0:
				continue
			var length := 0
			for line in text.substr(0, split).split("\r\n"):
				if line.to_lower().begins_with("content-length:"):
					length = int(line.split(":")[1].strip_edges())
			if client[1].size() < split + 4 + length:
				continue
			var path := text.get_slice(" ", 1)
			var body = JSON.parse_string(text.substr(split + 4))
			_answer(peer, path, body if body is Dictionary else {}, "\r\nauthorization: bearer access-" in text.to_lower())
			_clients.erase(client)

	func _answer(peer: StreamPeerTCP, path: String, body: Dictionary, logged_in: bool) -> void:
		var status := 200
		var reply := {}
		var token := str(body.get("refreshToken", ""))
		if path.ends_with("/auth/refresh"):
			if _live.has(token):
				_live.erase(token)
				reply = {"accessToken": "access-%d" % randi(), "refreshToken": issue(), "tokenType": "Bearer",
					"expiresIn": 900, "user": {"id": 7, "username": "luigi", "bestScore": 3, "mapsCompleted": 12, "rank": 1}}
				if user_skin != "none":
					reply.user.skin = user_skin
			else:
				status = 401
				reply = {"code": "invalid_token", "error": "Invalid token"}
		elif path.ends_with("/users/me/skin") and logged_in:
			user_skin = body.skin
			skins.append(user_skin)
			status = 204
		elif "/leaderboard?" in path and logged_in:
			reply = {"leaderboard": [], "me": {"position": 2, "score": 3, "next": {"username": "a", "score": 5}}}
		elif path.ends_with("/auth/logout"):
			_live.erase(token)
			status = 204
		else:
			status = 404
			reply = {"code": "not_found", "error": "Not found"}
		var payload := JSON.stringify(reply) if status != 204 else ""
		var head := "HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" \
			% [status, payload.to_utf8_buffer().size()]
		peer.put_data((head + payload).to_utf8_buffer())
		peer.disconnect_from_host()
