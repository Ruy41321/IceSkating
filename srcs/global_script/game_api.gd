# GameAPI.gd - communication with the backend REST API (autoload).
#
# Client: accounts and leaderboards through the public API (base URL from the ServiceRegistry).
#   Sessions: short-lived access token (auth_token, sent to the game server when connecting) plus a
#   rotating refresh token saved in user://settings.cfg; the access token is renewed before it expires.
#   The session survives restarts until the user logs out (or the server revokes it): at startup the
#   saved refresh token logs the user back in, and a network failure only postpones that (retried
#   every REFRESH_RETRY_SECONDS) instead of forgetting the session. GameAPI owns the logged-in state
#   (ClientManager.is_logged_in / user_data); the UI only listens to login_completed.
# Dedicated server (--server): the API's internal listener (API_SERVER_URL), every request carrying
#   X-Internal-Token = INTERNAL_API_SECRET.
extends Node

#region CONFIGURATION

const REQUEST_TIMEOUT = 15.0  # HTTP request timeout in seconds
var settings_path = "user://settings.cfg"  # var so tests do not touch the real settings
const REFRESH_MARGIN_SECONDS = 60  # renew the access token this long before it expires
const REFRESH_RETRY_SECONDS = 30  # retry delay when a renewal fails for network reasons

# Current access token (JWT). Read by ClientManager when authenticating with the game server.
var auth_token: String = ""
var refresh_token: String = ""
var access_token_expires_at: float = 0.0  # Unix time

# Base URL every endpoint path is appended to (always ends with "/", paths have no leading "/").
# Client: resolved through ServiceRegistry. Dedicated server: internal API from API_SERVER_URL.
var effective_api_base_url: String = ""
var is_server_instance: bool = false
var internal_api_secret: String = ""
var api_status: String = "unknown"  # "online", "offline", "unknown"
var last_api_check: float = 0.0

var startup_done: bool = false  # The first session restore attempt finished (tests wait for it)
var _refresh_timer: Timer
var _refresh_in_progress: bool = false

#endregion

#region SIGNALS

signal login_completed(success: bool, user_data: Dictionary, is_auto_login: bool)
signal login_failed(error_message: String)

#endregion

#region INITIALIZATION

func _ready() -> void:
	_refresh_timer = Timer.new()
	_refresh_timer.one_shot = true
	_refresh_timer.timeout.connect(_on_refresh_timer_timeout)
	add_child(_refresh_timer)
	configure_api_url()

func configure_api_url() -> void:
	"""Configure the API base URL: API_SERVER_URL on the dedicated server, the registry on clients"""
	is_server_instance = "--server" in OS.get_cmdline_args()
	if is_server_instance:
		effective_api_base_url = OS.get_environment("API_SERVER_URL")
		if not effective_api_base_url.is_empty() and not effective_api_base_url.ends_with("/"):
			effective_api_base_url += "/"
		internal_api_secret = OS.get_environment("INTERNAL_API_SECRET")
		if internal_api_secret.is_empty() and not effective_api_base_url.is_empty():
			GlobalVariables.d_warning("INTERNAL_API_SECRET is not set: the internal API will refuse every request", "NETWORK")
		GlobalVariables.d_info("API URL configured: " + effective_api_base_url, "NETWORK")
	else:
		await refresh_api_url()
		# Restore the saved session at startup (needs the API URL)
		await restore_saved_session()
	startup_done = true

func refresh_api_url() -> void:
	"""Client only: re-resolve the API base URL through the registry (cached for 30 seconds)"""
	if is_server_instance:
		return
	var url = await ServiceRegistry.resolve()
	if url != effective_api_base_url:
		effective_api_base_url = url
		GlobalVariables.d_info("API URL configured: " + effective_api_base_url, "NETWORK")

#endregion

#region SESSION PERSISTENCE

func _load_settings() -> ConfigFile:
	var config = ConfigFile.new()
	config.load(settings_path)  # a missing file just means an empty config
	return config

func _save_refresh_token(token: String) -> void:
	var config = _load_settings()
	config.set_value("authentication", "refresh_token", token)
	if config.has_section_key("authentication", "token"):
		config.erase_section_key("authentication", "token")  # legacy 7-day token, no longer valid
	var err = config.save(settings_path)
	if err != OK:
		GlobalVariables.d_error("Failed to save the session: " + str(err), "AUTHENTICATION")

func clear_saved_auth_token() -> void:
	"""Remove the saved session (refresh token)"""
	_save_refresh_token("")

func clear_saved_user_data() -> void:
	"""Remove the legacy saved user data section, if any"""
	var config = _load_settings()
	if config.has_section("user_data"):
		config.erase_section("user_data")
		config.save(settings_path)

func restore_saved_session() -> void:
	"""Auto-login: exchange the saved refresh token for a new session (retried later on network errors)"""
	refresh_token = _load_settings().get_value("authentication", "refresh_token", "")
	if refresh_token.is_empty():
		GlobalVariables.d_info("No saved session", "AUTHENTICATION")
		_save_refresh_token("")  # drops a legacy token if present
		return
	await _renew_session()

func has_saved_session() -> bool:
	"""A session exists (logged in, or a saved one still being restored)"""
	return not refresh_token.is_empty()

#endregion

#region AUTHENTICATION

func register_user(username: String, email: String, password: String, accept_terms: bool) -> Dictionary:
	"""
	Create an account. No session is opened: the user must confirm the email first.
	accept_terms: at least 14 years old, EULA accepted, privacy policy read; refused by the server otherwise.
	Returns {success, code, error, verification_email_sent}.
	"""
	var response = await _post("auth/register", {
		"username": username, "email": email, "password": password, "lang": LocalizationManager.current_language,
		"acceptTerms": accept_terms,
	})
	var result = _result(response)
	result["verification_email_sent"] = response.success and response.data.get("verificationEmailSent", false)
	return result

func open_legal_page(page: String) -> void:
	"""Open "privacy" or "eula" in the browser (they exist in Italian and English)"""
	var language = "it" if LocalizationManager.current_language == "it" else "en"
	OS.shell_open(ServiceRegistry.web_page_url(effective_api_base_url, page) + "?lang=" + language)

func login_user(login: String, password: String) -> Dictionary:
	"""
	Log in with username or email. On success stores the session and emits login_completed.
	Returns {success, code, error, user}; code "email_not_verified" means the email is not confirmed yet.
	"""
	if not await check_api_status():
		return _failure("network_error")
	var response = await _post("auth/login", {"login": login, "password": password})
	if response.success:
		_start_session(response.data)
		var user = convert_user_data_to_integers(response.data.get("user", {}))
		GlobalVariables.d_info("Login successful for: " + str(user.get("username", "")), "AUTHENTICATION")
		login_completed.emit(true, user, false)
		return {"success": true, "code": "", "error": "", "user": user}
	return _result(response)

func resend_verification_email(login: String) -> Dictionary:
	"""Ask for a new confirmation link (the answer is the same whether or not the account exists)"""
	return _result(await _post("auth/verify-email/resend", {"login": login, "lang": LocalizationManager.current_language}))

func request_password_reset(login: String) -> Dictionary:
	"""Ask for a password reset link (the answer is the same whether or not the account exists)"""
	return _result(await _post("auth/password-reset/request", {"login": login, "lang": LocalizationManager.current_language}))

func refresh_session() -> Dictionary:
	"""Rotate the refresh token and get a fresh access token. Returns {success, code, error, user}"""
	if refresh_token.is_empty():
		return _failure("invalid_token")
	if _refresh_in_progress:
		# A renewal is already running (the old refresh token is about to be rotated): wait for it.
		while _refresh_in_progress:
			await get_tree().process_frame
		return {"success": not auth_token.is_empty(), "code": "" if not auth_token.is_empty() else "invalid_token", "error": "", "user": ClientManager.user_data}
	_refresh_in_progress = true
	var response = await _post("auth/refresh", {"refreshToken": refresh_token})
	_refresh_in_progress = false
	if response.success:
		_start_session(response.data)
		return {"success": true, "code": "", "error": "", "user": convert_user_data_to_integers(response.data.get("user", {}))}
	return _result(response)

func verify_token(token: String) -> Dictionary:
	"""
	Check an access token and get the up-to-date user data ({valid, user}).
	Client: when asked about its own token, renews the session first if the token is about to expire.
	Server: verifies a peer's token on the internal API.
	"""
	if not is_server_instance and token == auth_token and not refresh_token.is_empty() \
			and Time.get_unix_time_from_system() > access_token_expires_at - REFRESH_MARGIN_SECONDS:
		await refresh_session()
		token = auth_token
	return await _make_sync_request(effective_api_base_url + "auth/verify", ["Authorization: Bearer " + token], HTTPClient.METHOD_GET)

func is_authenticated() -> bool:
	"""Check if user is currently authenticated"""
	return not auth_token.is_empty() and ClientManager.is_logged_in

func ensure_fresh_token() -> bool:
	"""Before using auth_token (e.g. connecting to the game server): renew it if it expired or is about to.
	Timers do not run while a phone app is suspended, so the token can be stale after a resume.
	Returns false when there is no usable session."""
	if refresh_token.is_empty():
		return false
	if Time.get_unix_time_from_system() > access_token_expires_at - REFRESH_MARGIN_SECONDS:
		await _renew_session()
	return not auth_token.is_empty() and Time.get_unix_time_from_system() < access_token_expires_at

func logout() -> void:
	"""Log out: revoke the session on the server (not awaited) and forget it locally"""
	if not refresh_token.is_empty():
		_post("auth/logout", {"refreshToken": refresh_token})
	_clear_session()
	GlobalVariables.d_info("User logged out", "AUTHENTICATION")

func delete_account(password: String) -> Dictionary:
	"""
	Permanently delete the logged-in account and all its data (the server asks for the password again).
	On success the session is forgotten locally (the server already revoked it). Returns {success, code, error}.
	"""
	await ensure_fresh_token()  # The access token must still be valid when the request arrives
	var response = await _make_sync_request(effective_api_base_url + "auth/delete-account",
		["Content-Type: application/json", "Authorization: Bearer " + auth_token], HTTPClient.METHOD_POST,
		JSON.stringify({"password": password}))
	if response.success:
		_clear_session()
		GlobalVariables.d_info("Account deleted", "AUTHENTICATION")
	return _result(response)

func handle_token_expiration() -> void:
	"""The session is no longer valid: forget it and ask the user to log in again"""
	GlobalVariables.d_warning("Authentication session expired", "AUTHENTICATION")
	_clear_session()
	login_failed.emit(LocalizationManager.get_error_message("INVALID_TOKEN"))

func _start_session(data: Dictionary) -> void:
	auth_token = data.get("accessToken", "")
	refresh_token = data.get("refreshToken", "")
	var expires_in = float(data.get("expiresIn", 900))
	access_token_expires_at = Time.get_unix_time_from_system() + expires_in
	_save_refresh_token(refresh_token)
	_refresh_timer.start(max(expires_in - REFRESH_MARGIN_SECONDS, 10.0))
	ClientManager.user_data = convert_user_data_to_integers(data.get("user", {}))
	ClientManager.is_logged_in = true
	sync_skin()  # Not awaited

func _clear_session() -> void:
	auth_token = ""
	refresh_token = ""
	access_token_expires_at = 0.0
	_refresh_timer.stop()
	clear_saved_auth_token()
	clear_saved_user_data()
	ClientManager.is_logged_in = false
	ClientManager.user_data = {}

func _on_refresh_timer_timeout() -> void:
	"""Keep auth_token valid while logged in (it is sent as is when connecting to the game server)"""
	await _renew_session()

func _renew_session() -> void:
	"""Refresh the session. The first success after a startup emits login_completed (auto-login);
	a revoked session logs the user out; a network failure keeps everything and retries later."""
	var was_logged_in = ClientManager.is_logged_in
	var result = await refresh_session()
	if result.success:
		if not was_logged_in:
			GlobalVariables.d_info("Auto-login successful for user: " + str(result.user.get("username", "")), "AUTHENTICATION")
			login_completed.emit(true, ClientManager.user_data, true)
	elif result.code == "invalid_token":
		GlobalVariables.d_warning("Saved session is no longer valid", "AUTHENTICATION")
		if was_logged_in:
			handle_token_expiration()
		else:
			_clear_session()
	else:
		GlobalVariables.d_warning("Session renewal postponed: " + str(result.error), "AUTHENTICATION")
		_refresh_timer.start(REFRESH_RETRY_SECONDS)

func _notification(what: int) -> void:
	# Back from the background (phones): the refresh timer did not run meanwhile
	if what == NOTIFICATION_APPLICATION_RESUMED and not is_server_instance and not refresh_token.is_empty():
		ensure_fresh_token()

#endregion

#region API STATUS MANAGEMENT

func check_api_status() -> bool:
	"""Check API status, cached for 30 seconds. Returns true if the API is online"""
	await refresh_api_url()
	var now = Time.get_unix_time_from_system()
	if now - last_api_check < 30 and api_status != "unknown":
		return api_status == "online"
	last_api_check = now
	var result = await _make_sync_request(effective_api_base_url + "health", [], HTTPClient.METHOD_GET)
	api_status = "online" if result.success else "offline"
	return api_status == "online"

#endregion

#region LEADERBOARDS

func get_leaderboard(limit: int = 10, offset: int = 0) -> Dictionary:
	"""Ranked leaderboard (best streak). Returns {success, leaderboard, me[, error]}, see _get_leaderboard"""
	return await _get_leaderboard("leaderboard", limit, offset, ["best_score", "position"])

func get_levels_leaderboard(limit: int = 10, offset: int = 0) -> Dictionary:
	"""Career leaderboard (levels completed). Returns {success, leaderboard, me[, error]}, see _get_leaderboard"""
	return await _get_leaderboard("leaderboard/levels", limit, offset, ["map_completed", "position"])

func _get_leaderboard(path: String, limit: int, offset: int, numeric_fields: Array) -> Dictionary:
	"""me: the logged-in player's own place, {position (null without a score), score, next ({username, score} of the
	closest player with a higher score, null for the first)}; {} without a session or from an older server"""
	var headers = []
	if await ensure_fresh_token():
		headers.append("Authorization: Bearer " + auth_token)
	var url = effective_api_base_url + path + "?limit=" + str(limit) + "&offset=" + str(offset)
	var response = await _make_sync_request(url, headers, HTTPClient.METHOD_GET)
	if response.success and response.data.has("leaderboard"):
		var rows = []
		for row in response.data.leaderboard:
			rows.append(_integers(row, numeric_fields))
		GlobalVariables.d_info("Leaderboard loaded: " + str(rows.size()) + " entries", "NETWORK")
		var me = response.data.get("me")
		me = _integers(me, ["position", "score"]) if me is Dictionary else {}
		if me.get("next") is Dictionary:
			me.next = _integers(me.next, ["score"])
		return {"success": true, "leaderboard": rows, "me": me}
	GlobalVariables.d_error("Leaderboard loading error: " + response.error, "NETWORK")
	return {"success": false, "error": response.error, "leaderboard": [], "me": {}}

func sync_skin() -> void:
	"""Tell the server the character worn now, shown in the leaderboards (at every new session and when it changes).
	Older servers do not send "skin" with the user and have no such route: nothing to do"""
	var skin = PlayerSkins.selected()
	if not ClientManager.is_logged_in or not ClientManager.user_data.has("skin") or ClientManager.user_data.skin == skin:
		return
	if not await ensure_fresh_token():
		return  # The next session sends it
	var response = await _make_sync_request(effective_api_base_url + "users/me/skin",
		["Content-Type: application/json", "Authorization: Bearer " + auth_token], HTTPClient.METHOD_POST, JSON.stringify({"skin": skin}))
	if response.success:
		ClientManager.user_data["skin"] = skin
	else:
		GlobalVariables.d_warning("The character was not saved on the server: " + str(response.error), "NETWORK")

#endregion

#region MAP MANAGEMENT (dedicated server)

func get_uncompleted_map(difficulty: int, user_id1: int, user_id2: int, target_moves: int) -> Dictionary:
	"""A map completed by neither user, with minimum moves close to target_moves (0 = any): {grid, name, id}, {} if none"""
	if difficulty <= 0 or user_id1 <= 0 or user_id2 <= 0:
		push_error("Invalid parameters for get_uncompleted_map")
		return {}
	if LevelManager.use_local_server:
		return {}
	var url = effective_api_base_url + "maps/uncompleted?difficulty=" + str(difficulty) \
		+ "&user_id1=" + str(user_id1) + "&user_id2=" + str(user_id2)
	if target_moves > 0:
		url += "&target_moves=" + str(target_moves)
	GlobalVariables.d_debug("Searching uncompleted map - Difficulty: " + str(difficulty) + " Users: " + str(user_id1) + ", " + str(user_id2), "MAP_GENERATION")
	var response = await _make_sync_request(url, [], HTTPClient.METHOD_GET)
	if response.success and response.data.has("mapName"):
		GlobalVariables.d_info("Map found: " + str(response.data.mapName) + " (ID: " + str(response.data.mapId) + ")", "MAP_MANAGEMENT")
		return {"grid": Array(response.data.grid.split("\n")), "name": response.data.mapName, "id": int(response.data.mapId)}
	if response.code == 404:
		GlobalVariables.d_debug("No uncompleted map found for specified parameters", "MAP_MANAGEMENT")
	else:
		GlobalVariables.d_error("Error searching map: " + str(response.error), "MAP_MANAGEMENT")
	return {}

func get_map_reserve() -> Array:
	"""Number of maps nobody has completed, for difficulty 1 to 5; [] on error"""
	var response = await _make_sync_request(effective_api_base_url + "maps/reserve", [], HTTPClient.METHOD_GET)
	if response.success and response.data.has("reserve"):
		return response.data.reserve.map(func(count): return int(count))
	GlobalVariables.d_error("Map reserve error: " + str(response.error), "MAP_MANAGEMENT")
	return []

func create_map(map_name: String, difficulty: int, min_moves: int, grid: Array) -> Dictionary:
	"""Store a generated map. Returns {success, map_id} or {success, error, name_taken}"""
	if LevelManager.use_local_server:
		return {"success": false, "error": "Local server mode does not support map creation"}
	var response = await _post("maps/new", {"map_name": map_name, "difficulty": difficulty, "min_moves": min_moves, "grid": "\n".join(grid)})
	if response.success:
		GlobalVariables.d_info("Map created successfully: " + str(response.data.mapName), "MAP_MANAGEMENT")
		return {"success": true, "map_id": int(response.data.mapId)}
	GlobalVariables.d_error("Map creation error: " + str(response.error), "MAP_MANAGEMENT")
	return {"success": false, "error": response.error, "name_taken": response.code == 409}

func update_map_stats(map_name: String, incr_played: bool, incr_completed: bool) -> Dictionary:
	"""Increment played_times and/or completed_times of a map. Returns {success, data, error}"""
	GlobalVariables.d_debug("Updating map statistics: " + str(map_name) + " (played: " + str(incr_played) + ", completed: " + str(incr_completed) + ")", "MAP_MANAGEMENT")
	var response = await _post("maps/update-stats", {"map_name": map_name, "incr_played": incr_played, "incr_completed": incr_completed})
	if not response.success:
		GlobalVariables.d_error("Map statistics update error: " + str(response.error), "MAP_MANAGEMENT")
	return {"success": response.success, "data": response.data, "error": response.error}

func register_map_completion(user_id: int, map_id: int, match_completion_strike: int) -> Dictionary:
	"""Career completion: +1 completed map (409 if already completed) and best score update"""
	return await _post_completion("maps/user-completed", user_id, map_id, match_completion_strike)

func register_ranked_map_completion(user_id: int, map_id: int, match_completion_strike: int) -> Dictionary:
	"""Ranked completion: only tracks the completion and updates the best score"""
	return await _post_completion("ranked/user-completed", user_id, map_id, match_completion_strike)

func _post_completion(path: String, user_id: int, map_id: int, strike: int) -> Dictionary:
	GlobalVariables.d_debug("Registering completion (" + path + "): User " + str(user_id) + ", Map " + str(map_id) + ", Strike " + str(strike), "MAP_MANAGEMENT")
	var response = await _post(path, {"user_id": user_id, "map_id": map_id, "completation_strike": strike})
	if not response.success:
		GlobalVariables.d_error("Failed to register completion: " + str(response.error), "MAP_MANAGEMENT")
	return {"success": response.success, "data": response.data, "error": response.error}

func handle_game_completion(map_name: String, map_id: int, user_id1: int, user_id2: int, has_win: bool = false, match_completion_strike: int = 0) -> void:
	"""Career: on a win update the map statistics and register the completion for both players"""
	if has_win:
		await update_map_stats(map_name, false, true)
		await register_map_completion(user_id1, map_id, match_completion_strike)
		if user_id1 != user_id2:
			await register_map_completion(user_id2, map_id, match_completion_strike)
	GlobalVariables.d_debug("Game completion handling finished for map: " + str(map_name), "GAME_STATE")

func handle_ranked_game_completion(map_name: String, map_id: int, user_id1: int, user_id2: int, has_win: bool = false, match_completion_strike: int = 0) -> void:
	"""Ranked: on a win update the map statistics and the best score of both players"""
	if has_win:
		await update_map_stats(map_name, false, true)
		await register_ranked_map_completion(user_id1, map_id, match_completion_strike)
		if user_id1 != user_id2:
			await register_ranked_map_completion(user_id2, map_id, match_completion_strike)
	GlobalVariables.d_debug("Ranked game completion handling finished for map: " + str(map_name), "RANKED_SYSTEM")

func get_max_maps_completed(user_ids: Array) -> Dictionary:
	"""Highest map_completed among the users. Returns {success, max_maps_completed, error}"""
	if user_ids.is_empty():
		GlobalVariables.d_warning("Empty user_ids array provided to get_max_maps_completed", "MAP_MANAGEMENT")
		return {"success": false, "error": "No user IDs provided", "max_maps_completed": 0}
	var response = await _post("users/max-maps-completed", {"user_ids": user_ids})
	if response.success:
		var max_value = int(response.data.get("max_maps_completed", 0))
		GlobalVariables.d_info("Max maps completed retrieved: " + str(max_value), "MAP_MANAGEMENT")
		return {"success": true, "max_maps_completed": max_value, "error": ""}
	GlobalVariables.d_error("Failed to get max maps completed: " + str(response.error), "MAP_MANAGEMENT")
	return {"success": false, "error": response.error, "max_maps_completed": 0}

#endregion

#region USER DATA PROCESSING

func convert_user_data_to_integers(user_data: Dictionary) -> Dictionary:
	"""Convert the numeric user fields (JSON numbers are floats) to integers for display"""
	return _integers(user_data, ["id", "mapsCompleted", "bestScore", "rank"])

func _integers(data: Dictionary, fields: Array) -> Dictionary:
	var processed = data.duplicate()
	for field in fields:
		if processed.get(field) is float:
			processed[field] = int(processed[field])
	return processed

#endregion

#region HTTP REQUEST HANDLING

func _post(path: String, body: Dictionary) -> Dictionary:
	return await _make_sync_request(effective_api_base_url + path, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(body))

func _make_sync_request(url: String, headers: Array, method: int, data: String = "") -> Dictionary:
	"""
	Send a request and wait for it. Returns {success, code, data, error}; code 0 = network error.
	"""
	if is_server_instance and not internal_api_secret.is_empty():
		headers = headers + ["X-Internal-Token: " + internal_api_secret]
	var http = HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT
	add_child(http)
	if http.request(url, headers, method, data) != OK:
		http.queue_free()
		return {"success": false, "code": 0, "data": {}, "error": "Error sending HTTP request"}
	var response = await http.request_completed
	http.queue_free()
	return process_response(response[0], response[1], response[3])

func process_response(result: int, response_code: int, body: PackedByteArray) -> Dictionary:
	"""Turn an HTTPRequest result into {success, code, data, error}"""
	var json = JSON.new()
	var parsed = json.parse(body.get_string_from_utf8()) == OK and json.data is Dictionary
	var response = {
		"success": result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300,
		"code": response_code if result == HTTPRequest.RESULT_SUCCESS else 0,
		"data": json.data if parsed else {},
		"error": "",
	}
	if result != HTTPRequest.RESULT_SUCCESS:
		response.error = get_network_error_message(result)
		refresh_api_url()  # the backend may have moved: ask the registry again (not awaited)
	elif not response.success:
		response.error = response.data.get("error", "API server error")
	return response

func get_network_error_message(result: int) -> String:
	"""Get error message for network errors"""
	match result:
		HTTPRequest.RESULT_CANT_CONNECT:
			return "Unable to connect to API server"
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "Unable to resolve server address"
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "Connection error to server"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "SSL/TLS error"
		HTTPRequest.RESULT_TIMEOUT:
			return "Request timeout"
		_:
			return "Unknown network error"

#endregion

#region ERROR HANDLING

func _result(response: Dictionary) -> Dictionary:
	"""{success, code, error}: code is the API's error code, error a localized message for the user"""
	if response.success:
		return {"success": true, "code": "", "error": "", "user": {}}
	return _failure(error_code_of(response))

func _failure(code: String) -> Dictionary:
	return {"success": false, "code": code, "error": LocalizationManager.get_error_message(code.to_upper()), "user": {}}

func error_code_of(response: Dictionary) -> String:
	"""Error code for a failed response, e.g. "invalid_credentials", "email_not_verified", "invalid_email" """
	if response.code == 0:
		return "network_error"
	if response.code == 429:
		return "rate_limited"
	var code = str(response.data.get("code", ""))
	if code == "invalid_request" and response.data.has("field"):
		var field = str(response.data.field)
		return "invalid_password" if field in ["password", "newPassword"] else "invalid_" + field
	if code.is_empty():
		return "server_error" if response.code >= 500 else "unknown"
	return code

#endregion
