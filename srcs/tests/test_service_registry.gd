extends RefCounted
# Offline tests for ServiceRegistry: signature verification, failure handling, URL helpers.
# The live lookup against the real registry is tests/integration/registry_live.gd.

const Registry = preload("res://global_script/service_registry.gd")

# A real answer captured from the production registry (signed with the embedded key).
const PAYLOAD = "eyJrZXkiOiJpY2Utc2thdGluZy1hcGkiLCJlbnZpcm9ubWVudCI6InByb2R1Y3Rpb24iLCJkaXNwbGF5TmFtZSI6IkljZSBTa2F0aW5nIEFwaSIsImJhc2VVcmwiOiJodHRwczovL2ljZXNrYXRpbmcubHVpZ2lwZW5uaXNpLmRldi9hcGkvdjEvIiwidXBkYXRlZEF0IjoiMjAyNi0xMS0wN1QxMTo0MzoxN1oiLCJpc3N1ZWRBdCI6IjIwMjYtMTEtMDdUMTE6NDk6MzBaIn0="
const SIGNATURE = "MEYCIQCID8cUuVWnqwACWc8b5fn2XVAeBHW4K42ATZStRcC65wIhALQllwrj4pb/OSZPScne8JN3r0c4Zv1zX8G0emeMEhFh"
const BASE_URL = "https://iceskating.luigipennisi.dev/api/v1/"

var failures := 0

func run() -> int:
	test_verify_response()
	test_failed_lookup_keeps_cache()
	test_retry_after_and_backoff()
	test_websocket_url()
	test_web_page_url()
	return failures

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", message)

static func envelope(payload: String, signature: String) -> String:
	return JSON.stringify({"payload": payload, "signature": signature, "keyId": "99de1a87d38ec7f2", "algorithm": "ecdsa-p256-sha256"})

func test_verify_response() -> void:
	check(Registry.verify_response(envelope(PAYLOAD, SIGNATURE)) == BASE_URL, "valid answer must verify")

	var claim = Marshalls.base64_to_utf8(PAYLOAD)
	var moved = Marshalls.utf8_to_base64(claim.replace("iceskating.luigipennisi.dev", "evil.example.com"))
	check(Registry.verify_response(envelope(moved, SIGNATURE)) == "", "tampered payload must be rejected")

	var signature = Marshalls.base64_to_raw(SIGNATURE)
	signature[20] = signature[20] ^ 1
	check(Registry.verify_response(envelope(PAYLOAD, Marshalls.raw_to_base64(signature))) == "", "tampered signature must be rejected")

	check(Registry.verify_response(envelope(PAYLOAD, "")) == "", "missing signature must be rejected")
	check(Registry.verify_response("not json") == "", "garbage must be rejected")
	check(Registry.verify_response('{"error":"not_found","message":"x"}') == "", "unsigned error must be rejected")

func test_failed_lookup_keeps_cache() -> void:
	var registry = Registry.new()
	registry.base_url = "https://cached.example.com/api/v1/"
	var tampered = envelope(PAYLOAD, SIGNATURE.replace("MEYC", "MEYD")).to_utf8_buffer()
	registry.handle_response(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), tampered)
	check(registry.base_url == "https://cached.example.com/api/v1/", "rejected answer must keep the cached URL")
	registry.handle_response(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	check(registry.base_url == "https://cached.example.com/api/v1/", "network error must keep the cached URL")
	registry.free()

func test_retry_after_and_backoff() -> void:
	var registry = Registry.new()
	var none = PackedByteArray()
	check(registry.handle_response(HTTPRequest.RESULT_SUCCESS, 503, PackedStringArray(), none) == 30, "first failure waits 30 s")
	check(registry.handle_response(HTTPRequest.RESULT_SUCCESS, 404, PackedStringArray(), none) == 60, "second failure waits 60 s")
	check(registry.handle_response(HTTPRequest.RESULT_SUCCESS, 429, PackedStringArray(["Retry-After: 900"]), none) == 900, "429 honours Retry-After")
	for i in 5:
		registry.handle_response(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), none)
	check(registry.handle_response(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), none) == 300, "backoff is capped at 300 s")
	registry.free()
	check(Registry.retry_after(PackedStringArray(["retry-after: 7"])) == 7, "Retry-After is case-insensitive")

func test_web_page_url() -> void:
	check(Registry.web_page_url(BASE_URL, "eula") == "https://iceskating.luigipennisi.dev/eula", "page on the host of the API")
	check(Registry.web_page_url("http://127.0.0.1:8080/api/v1/", "privacy") == "http://127.0.0.1:8080/privacy", "local backend, port kept")
	check(Registry.web_page_url("", "privacy") == "https://iceskating.luigipennisi.dev/privacy", "backend unknown (offline): default website")

func test_websocket_url() -> void:
	check(Registry.websocket_url_for(BASE_URL) == "wss://iceskating.luigipennisi.dev/ws", "https -> wss")
	check(Registry.websocket_url_for("http://localhost:8443/api/v1/") == "ws://localhost:8443/ws", "http -> ws, port kept")
	check(Registry.websocket_url_for("") == "", "no base URL -> no WebSocket URL")
