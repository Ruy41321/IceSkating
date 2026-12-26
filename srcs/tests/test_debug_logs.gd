extends RefCounted
# What each kind of build prints: release exports only errors and warnings, the exported dedicated server also its
# start, rooms and map reserve, development runs the detailed logs.

var failures := 0

func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		failures += 1

func run() -> int:
	var level: int = DebugManager.current_debug_level
	var categories: Dictionary = DebugManager.debug_categories
	var Level = DebugManager.Level

	_use(true, false)
	check(DebugManager.is_enabled(Level.ERROR, "MENU") and DebugManager.is_enabled(Level.WARNING, "LOCALIZATION"), "release: errors and warnings of any category")
	check(not DebugManager.is_enabled(Level.INFO, "GENERAL") and not DebugManager.is_enabled(Level.INFO, "SERVER"), "release: nothing else")

	_use(true, true)
	check(DebugManager.is_enabled(Level.INFO, "SERVER") and DebugManager.is_enabled(Level.INFO, "ROOM_MANAGEMENT"), "release server: start, map reserve and rooms")
	check(not DebugManager.is_enabled(Level.INFO, "NETWORK") and not DebugManager.is_enabled(Level.DEBUG, "ROOM_MANAGEMENT"), "release server: no details")

	_use(false, false)
	check(DebugManager.is_enabled(Level.DEBUG, "NETWORK"), "development: detailed logs")
	_use(false, true)
	check(DebugManager.is_enabled(Level.DEBUG, "NETWORK") and DebugManager.is_enabled(Level.INFO, "SERVER"), "development server: detailed logs")

	DebugManager.current_debug_level = level
	DebugManager.debug_categories = categories
	return failures

func _use(is_release: bool, is_dedicated_server: bool) -> void:
	var settings := DebugConfig.get_preset_settings(DebugConfig.current_preset(is_release, is_dedicated_server))
	DebugManager.current_debug_level = settings.level
	DebugManager.debug_categories = settings.categories
