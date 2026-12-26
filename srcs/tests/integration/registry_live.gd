extends SceneTree
# Live test against the production service registry (needs Internet). Run from the repository root:
#   godot --headless --path srcs --script res://tests/integration/registry_live.gd
# Uses a separate cache file, so the real user://settings.cfg is never touched.

# Loaded on the first frame: service_registry.gd uses autoloads, which do not exist at compile time.
var Registry: GDScript
const CACHE = "user://test_registry_cache.cfg"
const EXPECTED = "https://iceskating.luigipennisi.dev/api/v1/"
const UNREACHABLE = "https://127.0.0.1:9"

var failures := 0

func check(condition: bool, message: String) -> void:
	print(("  ok: " if condition else "  FAIL: ") + message)
	if not condition:
		failures += 1

func new_registry(url: String) -> Node:
	var registry = Registry.new()
	registry.registry_url = url
	registry.cache_file = CACHE
	root.add_child(registry)  # _ready loads the cache
	return registry

func _initialize() -> void:
	process_frame.connect(run, CONNECT_ONE_SHOT)  # not _process: an awaiting _process would quit

func run() -> void:
	Registry = load("res://global_script/service_registry.gd")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CACHE))

	var live = new_registry("https://registry.luigipennisi.dev")
	check(await live.resolve() == EXPECTED, "real registry returns the verified base URL")
	live.queue_free()

	var offline_with_cache = new_registry(UNREACHABLE)
	check(await offline_with_cache.resolve() == EXPECTED, "registry unreachable: the cached URL from disk is used")
	offline_with_cache.queue_free()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(CACHE))
	var offline_no_cache = new_registry(UNREACHABLE)
	check(await offline_no_cache.resolve() == "", "registry unreachable and no cache: backend unavailable")
	offline_no_cache.queue_free()

	print("REGISTRY LIVE TEST PASSED" if failures == 0 else "REGISTRY LIVE TEST FAILED: " + str(failures))
	quit(1 if failures > 0 else 0)
