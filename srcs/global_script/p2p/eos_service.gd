class_name EosService
extends Node
# Thin wrapper over the IEOS singleton of the EOSG GDExtension (Epic Online Services for Godot):
# platform setup, anonymous Device ID login, lobbies. P2P transport is EOSGMultiplayerPeer.
#
# Everything is reached dynamically (Engine.get_singleton / ClassDB), never by class name, so this
# script compiles and the game runs where the extension is missing: Web export, dedicated server,
# or a checkout where tools/install_eosg.sh has not been run. Check is_supported() first.
# Every async call returns an EOS result code (RESULT_*); TIMED_OUT if EOS never answered.

signal lobby_member_status(lobby_id: String, user_id: String, status: int)  # status: MEMBER_*

const SOCKET_NAME = "IceSkating"  # P2P socket shared by host and joiner

# EOS_EResult values used here
const RESULT_SUCCESS = 0
const RESULT_NO_CONNECTION = 1
const RESULT_INVALID_USER = 3
const RESULT_ALREADY_CONFIGURED = 15
const RESULT_DUPLICATE_NOT_ALLOWED = 24
const RESULT_TIMED_OUT = 27
const RESULT_LOBBY_TOO_MANY_PLAYERS = 9004
# EOS_ELobbyMemberStatus
const MEMBER_JOINED = 0
const MEMBER_LEFT = 1
const MEMBER_DISCONNECTED = 2
const MEMBER_KICKED = 3
const MEMBER_CLOSED = 5

const LOGIN_STATUS_LOGGED_IN = 2  # EOS_ELoginStatus
const DEVICEID_ACCESS_TOKEN = 10  # EOS_EExternalCredentialType
const PERMISSION_PUBLIC_ADVERTISED = 0  # EOS_ELobbyPermissionLevel: needed to find the lobby by attribute
const ATTRIBUTE_PUBLIC = 0
const COMPARISON_EQUAL = 0
const CALLBACK_TIMEOUT_SEC = 20.0
const LOG_ALL_CATEGORIES = 0x7fffffff  # EOS_ELogCategory
const LOG_LEVEL_OFF = 0  # EOS_ELogLevel
const LOG_LEVEL_WARNING = 300

var ieos: Object = null
var product_user_id: String = ""
var _display_name: String = ""

static func is_supported() -> bool:
	return Engine.has_singleton("IEOS") and ClassDB.class_exists("EOSGMultiplayerPeer")

func _ready() -> void:
	ieos = Engine.get_singleton("IEOS")
	Signal(ieos, "lobby_interface_lobby_member_status_received_callback").connect(
		func(data: Dictionary): lobby_member_status.emit(data.lobby_id, data.target_user_id, data.current_status))
	Signal(ieos, "connect_interface_auth_expiration").connect(_renew_login)

func _process(_delta: float) -> void:
	ieos.tick()  # EOS callbacks are only delivered while the platform is ticked

func _exit_tree() -> void:
	# Shut EOS down while the engine is still alive: left to the extension's own teardown at exit, the
	# process hangs (or crashes on the SDK's last log callbacks into freed scripts)
	ieos.logging_interface_set_log_level(LOG_ALL_CATEGORIES, LOG_LEVEL_OFF)
	if Signal(ieos, "logging_interface_callback").is_connected(_on_sdk_log):
		Signal(ieos, "logging_interface_callback").disconnect(_on_sdk_log)
	ieos.platform_interface_release()
	ieos.platform_interface_shutdown()

func _on_sdk_log(message: Dictionary) -> void:
	GlobalVariables.d_warning("EOS SDK [%s] %s" % [message.category, message.message], "NETWORK")

func is_logged_in() -> bool:
	"""Asks the SDK: a login that could not be renewed (e.g. the phone was asleep) expires"""
	return product_user_id != "" and ieos.connect_interface_get_login_status(product_user_id) == LOGIN_STATUS_LOGGED_IN

#region PLATFORM AND LOGIN

func initialize(credentials: Dictionary, cache_name: String = "eos-cache") -> int:
	"""Initialize the SDK and create the platform. credentials: product_id, sandbox_id, deployment_id, client_id, client_secret"""
	var version = str(ProjectSettings.get_setting("application/config/version"))
	# EOS rejects an empty product version (InvalidParameters), and the project setting is empty by default
	var result = ieos.platform_interface_initialize(EosOptions.new({
		"product_name": "Ice Skating", "product_version": version if version != "" else "1.0"}))
	if result != RESULT_SUCCESS and result != RESULT_ALREADY_CONFIGURED:
		return result
	# Forward the SDK's own warnings/errors to our log (-- --eos-log=500 for verbose)
	Signal(ieos, "logging_interface_callback").connect(_on_sdk_log)
	ieos.logging_interface_set_log_level(LOG_ALL_CATEGORIES, int(ServerManager.get_cmdline_value("eos-log", str(LOG_LEVEL_WARNING))))
	var options = credentials.duplicate()
	options["cache_directory"] = ProjectSettings.globalize_path("user://" + cache_name)
	for unused in ["encryption_key", "override_country_code", "override_locale_code"]:
		options[unused] = ""  # Strings must be "": a missing one would reach the SDK as "<null>"
	options["flags"] = 2  # EOS_PF_DISABLE_OVERLAY: no Epic overlay (no Epic account is used)
	options["tick_budget_in_milliseconds"] = 2
	options["rtc_options"] = EosOptions.new()  # Read unconditionally by IEOS: must not be null
	return RESULT_SUCCESS if ieos.platform_interface_create(EosOptions.new(options)) else RESULT_NO_CONNECTION

func login(display_name: String, new_device_id: bool = false) -> int:
	"""Anonymous login with the Device ID of this device (no account). new_device_id discards the stored
	one first and so gives a new Product User ID: used to run two players on the same PC."""
	if new_device_id:
		ieos.connect_interface_delete_device_id(EosOptions.new())
		await _wait("connect_interface_delete_device_id_callback")
	_display_name = display_name
	ieos.connect_interface_create_device_id(EosOptions.new({"device_model": OS.get_name() + " " + OS.get_model_name()}))
	var created = await _wait("connect_interface_create_device_id_callback")
	if created.result_code != RESULT_SUCCESS and created.result_code != RESULT_DUPLICATE_NOT_ALLOWED:
		return created.result_code  # DuplicateNotAllowed = this device already has an ID: reuse it

	var result = await _connect_login()
	if result.result_code == RESULT_INVALID_USER:
		# First launch on this device: create the EOS user, then log in again. The second login also
		# initializes the EOSG P2P layer, which only listens to successful login callbacks.
		ieos.connect_interface_create_user(EosOptions.new({"continuance_token": result.continuance_token}))
		var user = await _wait("connect_interface_create_user_callback")
		if user.result_code != RESULT_SUCCESS:
			return user.result_code
		result = await _connect_login()
	if result.result_code == RESULT_SUCCESS:
		product_user_id = result.local_user_id
	return result.result_code

func _renew_login(_data: Dictionary) -> void:
	"""A login lasts one hour and EOS warns shortly before it expires: logging in again renews it, also during a match"""
	var result = await _connect_login()
	if result.result_code == RESULT_SUCCESS:
		GlobalVariables.d_info("EOS login renewed", "NETWORK")
	else:
		GlobalVariables.d_warning("EOS login renewal failed: result %d" % result.result_code, "NETWORK")

func _connect_login() -> Dictionary:
	ieos.connect_interface_login(EosOptions.new({
		"credentials": EosOptions.new({"type": DEVICEID_ACCESS_TOKEN}),
		"user_login_info": EosOptions.new({"display_name": _display_name, "nsa_id_token": ""})}))
	return await _wait("connect_interface_login_callback")

#endregion

#region LOBBIES

func create_lobby(max_members: int, attributes: Dictionary) -> Dictionary:
	"""Create a public lobby owned by the local user with string attributes. Returns {result_code, lobby_id}"""
	ieos.lobby_interface_create_lobby(EosOptions.new({
		"local_user_id": product_user_id, "lobby_id": "", "max_lobby_members": max_members,
		"permission_level": PERMISSION_PUBLIC_ADVERTISED, "bucket_id": "iceskating", "disable_host_migration": true}))
	var created = await _wait("lobby_interface_create_lobby_callback")
	if created.result_code != RESULT_SUCCESS:
		return {"result_code": created.result_code, "lobby_id": ""}

	var lobby_id: String = created.lobby_id
	var modification = ieos.lobby_interface_update_lobby_modification(EosOptions.new({"local_user_id": product_user_id, "lobby_id": lobby_id}))
	if modification.result_code != RESULT_SUCCESS:
		return {"result_code": modification.result_code, "lobby_id": lobby_id}
	for key in attributes:
		modification.lobby_modification.add_attribute(key, str(attributes[key]), ATTRIBUTE_PUBLIC)
	ieos.lobby_interface_update_lobby(EosOptions.new({"lobby_modification": modification.lobby_modification}))
	var updated = await _wait("lobby_interface_update_lobby_callback")
	return {"result_code": updated.result_code, "lobby_id": lobby_id}

func find_lobbies(key: String, value: String) -> Dictionary:
	"""Search lobbies whose attribute key == value. Returns {result_code, lobbies: Array of EOSGLobbyDetails}"""
	var search = ieos.lobby_interface_create_lobby_search(EosOptions.new({"max_results": 10}))
	if search.result_code != RESULT_SUCCESS:
		return {"result_code": search.result_code, "lobbies": []}
	search.lobby_search.set_parameter(key, value, COMPARISON_EQUAL)
	search.lobby_search.find(product_user_id)
	var found = await _wait("lobby_search_find_callback")
	var lobbies = []
	if found.result_code == RESULT_SUCCESS:
		for i in search.lobby_search.get_search_result_count():
			var copy = search.lobby_search.copy_search_result_by_index(i)
			if copy.result_code == RESULT_SUCCESS:
				lobbies.append(copy.lobby_details)
	return {"result_code": found.result_code, "lobbies": lobbies}

static func get_lobby_attribute(details: Object, key: String) -> String:
	var attribute = details.copy_attribute_by_key(key)
	return str(attribute.attribute.data.value) if attribute.result_code == RESULT_SUCCESS else ""

static func get_lobby_info(details: Object) -> Dictionary:
	"""lobby_id, lobby_owner_user_id, available_slots, max_members, ..."""
	return details.copy_info().get("lobby_details", {})

func join_lobby(details: Object) -> int:
	ieos.lobby_interface_join_lobby(EosOptions.new({"lobby_details": details, "local_user_id": product_user_id}))
	return (await _wait("lobby_interface_join_lobby_callback")).result_code

func leave_lobby(lobby_id: String, is_owner: bool) -> void:
	"""The owner destroys the lobby (members are notified with MEMBER_CLOSED), a member just leaves it"""
	var options = EosOptions.new({"local_user_id": product_user_id, "lobby_id": lobby_id})
	if is_owner:
		ieos.lobby_interface_destroy_lobby(options)
		await _wait("lobby_interface_destroy_lobby_callback")
	else:
		ieos.lobby_interface_leave_lobby(options)
		await _wait("lobby_interface_leave_lobby_callback")

#endregion

#region P2P

static func create_peer() -> MultiplayerPeer:
	return ClassDB.instantiate("EOSGMultiplayerPeer")

#endregion

func _wait(callback_name: String, timeout: float = CALLBACK_TIMEOUT_SEC) -> Dictionary:
	"""Await an IEOS callback signal; {result_code: RESULT_TIMED_OUT} if it does not arrive in time"""
	var callback = Signal(ieos, callback_name)
	var state = {"done": false, "data": {"result_code": RESULT_TIMED_OUT}}
	var on_callback = func(data: Dictionary):
		state.done = true
		state.data = data
	callback.connect(on_callback, CONNECT_ONE_SHOT)
	var deadline = Time.get_ticks_msec() + int(timeout * 1000)
	while not state.done and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if callback.is_connected(on_callback):
		callback.disconnect(on_callback)
	return state.data
