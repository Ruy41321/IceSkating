extends RefCounted
# Every language has exactly the keys of English with the same %-placeholders (so get_text never shows a
# raw key or fails to format), and device locales map to our languages. Run through tests/run_tests.gd.

var failures := 0


func run() -> int:
	var english: Dictionary = LocalizationManager.LANGUAGES.en.TEXTS
	for code in LocalizationManager.LANGUAGES:
		var texts: Dictionary = LocalizationManager.LANGUAGES[code].TEXTS
		var missing := english.keys().filter(func(key): return not texts.has(key))
		var extra := texts.keys().filter(func(key): return not english.has(key))
		check(missing.is_empty() and extra.is_empty(), "%s: same keys as English (missing %s, extra %s)" % [code, missing, extra])
		for key in english:
			if texts.has(key):
				check(_placeholders(texts[key]) == _placeholders(english[key]), "%s: placeholders of %s" % [code, key])
				check(texts[key].strip_edges() != "", "%s: %s is not empty" % [code, key])
		check(LocalizationManager.NATIVE_NAMES.has(code), "%s has a native name" % code)

	var previous: String = LocalizationManager.current_language
	LocalizationManager.current_language = "de"
	check(LocalizationManager.get_text("hud_moves", [3]) == "Züge 3", "German text formatted")
	check(LocalizationManager.get_error_message("RATE_LIMITED") == LocalizationManager.LANGUAGES.de.TEXTS.error_rate_limited, "API error code translated")
	check(LocalizationManager.get_error_message("SOMETHING_NEW") == LocalizationManager.LANGUAGES.de.TEXTS.error_unknown, "unknown error code")
	check(LocalizationManager.get_short_code("pt_BR") == "PT", "short code")
	LocalizationManager.current_language = previous

	check(LocalizationManager.language_for_locale("pt_PT") == "pt_BR" and LocalizationManager.language_for_locale("de_AT") == "de"
		and LocalizationManager.language_for_locale("es") == "es" and LocalizationManager.language_for_locale("ja_JP") == "",
		"device locales map to our languages")
	return failures


func _placeholders(text: String) -> Array:
	var found := []
	var regex := RegEx.create_from_string("%[sd]")
	for match in regex.search_all(text):
		found.append(match.get_string())
	return found


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		print("  FAIL: ", label)
