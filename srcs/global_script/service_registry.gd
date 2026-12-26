extends Node
# Resolves the backend base URL through the ServiceRegistry, so the backend can move without a new
# client release. The client asks the registry, verifies the ECDSA P-256 signature with the public
# key embedded below, and caches the last verified baseUrl (in memory and in user://settings.cfg).
# Used by clients only: the dedicated server gets its private API URL from API_SERVER_URL.

var registry_url := "https://registry.luigipennisi.dev"  # var so tests can point it elsewhere
const DEFAULT_WEBSITE = "https://iceskating.luigipennisi.dev"  # Web pages while no base URL is known (offline)
const SERVICE_KEY = "ice-skating-api"
const ENVIRONMENT = "production"
# Base64 DER SubjectPublicKeyInfo of the registry signing key (keyId 99de1a87d38ec7f2). It is
# embedded in the build on purpose: never fetch it at runtime (a fake registry would send its own).
const PUBLIC_KEY = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEbAZBcQwfzxA54CzUXNIxspgCycPy+f6/XU3y8o+j74etKz70HCpJmVZsNPv1UbQzhb8JEmVUrmvSmRHe8rrzNg=="

const REQUEST_TIMEOUT = 5.0  # seconds: the lookup must never block the client for long
const FRESH_SECONDS = 30  # a verified answer is reused for this long (server Cache-Control max-age)
const RETRY_SECONDS = 30  # first wait after a failed lookup; doubles on each failure in a row
const MAX_RETRY_SECONDS = 300

signal lookup_finished

var cache_file := "user://settings.cfg"  # var so tests do not touch the real settings
var base_url := ""  # last verified baseUrl (always ends with "/"), "" if none yet
var _next_lookup_msec := 0  # no registry call before this Time.get_ticks_msec()
var _failures := 0
var _busy := false

func _ready() -> void:
	var config = ConfigFile.new()
	if config.load(cache_file) == OK:
		base_url = config.get_value("service_registry", "api_base_url", "")

func resolve() -> String:
	"""Returns the backend base URL, asking the registry only when the cached answer is stale.
	On any failure the last verified URL is kept; "" means the backend is unavailable."""
	if _busy:
		await lookup_finished
		return base_url
	if Time.get_ticks_msec() < _next_lookup_msec:
		return base_url

	_busy = true
	var http = HTTPRequest.new()
	add_child(http)
	http.timeout = REQUEST_TIMEOUT
	var lookup_url = "%s/v1/services/%s?environment=%s" % [registry_url, SERVICE_KEY, ENVIRONMENT]
	var response = [HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray()]
	if http.request(lookup_url) == OK:
		response = await http.request_completed
	http.queue_free()

	var wait_seconds = handle_response(response[0], response[1], response[2], response[3])
	_next_lookup_msec = Time.get_ticks_msec() + wait_seconds * 1000
	_busy = false
	lookup_finished.emit()
	return base_url

func handle_response(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> int:
	"""Applies a registry answer and returns the seconds to wait before the next lookup."""
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		var verified_url = verify_response(body.get_string_from_utf8())
		if verified_url != "":
			_failures = 0
			if verified_url != base_url:
				base_url = verified_url
				save_cache()
			return FRESH_SECONDS
		GlobalVariables.d_error("Service registry answer rejected: invalid signature or content", "NETWORK")
	elif code == 404:
		GlobalVariables.d_error("Service registry: '%s' is not registered or disabled" % SERVICE_KEY, "NETWORK")
	else:
		GlobalVariables.d_warning("Service registry unreachable (result %d, HTTP %d)" % [result, code], "NETWORK")

	if base_url == "":
		GlobalVariables.d_error("Backend unavailable: no verified API base URL", "NETWORK")
	_failures += 1
	var wait_seconds = mini(RETRY_SECONDS << (_failures - 1), MAX_RETRY_SECONDS)
	if code == 429:
		wait_seconds = maxi(wait_seconds, retry_after(headers))
	return wait_seconds

func save_cache() -> void:
	var config = ConfigFile.new()
	config.load(cache_file)  # keep the other settings; a missing file just starts empty
	config.set_value("service_registry", "api_base_url", base_url)
	config.save(cache_file)

static func verify_response(body: String) -> String:
	"""Returns the baseUrl of a signed registry answer, or "" if anything does not check out.
	The signature is verified over the decoded payload bytes exactly as received."""
	var json = JSON.new()  # parse() instead of parse_string(): no engine error spam on non-JSON bodies
	if json.parse(body) != OK:
		return ""
	var envelope = json.data
	if not envelope is Dictionary or not envelope.get("payload") is String or not envelope.get("signature") is String:
		return ""
	var payload = Marshalls.base64_to_raw(envelope.payload)
	var signature = Marshalls.base64_to_raw(envelope.signature)
	if payload.is_empty() or signature.is_empty():
		return ""

	var key = CryptoKey.new()
	if key.load_from_string("-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----\n" % PUBLIC_KEY, true) != OK:
		return ""
	var hashing = HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(payload)
	if not Crypto.new().verify(HashingContext.HASH_SHA256, hashing.finish(), signature, key):
		return ""

	var claim = JSON.parse_string(payload.get_string_from_utf8())
	if not claim is Dictionary or claim.get("key") != SERVICE_KEY or claim.get("environment") != ENVIRONMENT:
		return ""
	var url = claim.get("baseUrl")
	if not url is String or not (url.begins_with("https://") or url.begins_with("http://")) or not url.ends_with("/"):
		return ""
	return url

static func retry_after(headers: PackedStringArray) -> int:
	for header in headers:
		if header.to_lower().begins_with("retry-after:"):
			return maxi(header.get_slice(":", 1).strip_edges().to_int(), 1)
	return RETRY_SECONDS

static func web_page_url(api_base_url: String, page: String) -> String:
	"""A page of the backend's website ("privacy", "eula"), served on the same host as the API"""
	var scheme_end = api_base_url.find("://")
	if scheme_end == -1:
		return DEFAULT_WEBSITE + "/" + page
	return api_base_url.substr(0, api_base_url.find("/", scheme_end + 3)) + "/" + page

static func websocket_url_for(api_base_url: String) -> String:
	"""The game server is served at /ws on the same host as the API (TLS proxy):
	https://host/api/v1/ -> wss://host/ws, http://host/... -> ws://host/ws."""
	var scheme_end = api_base_url.find("://")
	if scheme_end == -1:
		return ""
	var host = api_base_url.substr(scheme_end + 3).get_slice("/", 0)
	return ("wss://" if api_base_url.begins_with("https://") else "ws://") + host + "/ws"
