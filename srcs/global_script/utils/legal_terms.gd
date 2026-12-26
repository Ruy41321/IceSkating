class_name LegalTerms
extends RefCounted
# Acceptance of the EULA by who plays without an account ("Play with a friend"). It stays on this device, in the
# settings file; accounts accept it when they register and the backend keeps that.

const VERSION := "1.2"  # Bump together with data-version in the backend's docker/api/public/eula.html: everybody is asked again
const SECTION := "legal"


static func are_accepted() -> bool:
	var config := ConfigFile.new()
	return config.load(Settings.path) == OK and config.get_value(SECTION, "accepted_version", "") == VERSION


static func accept() -> void:
	var config := ConfigFile.new()
	config.load(Settings.path)  # Keep the other sections
	config.set_value(SECTION, "accepted_version", VERSION)
	config.set_value(SECTION, "accepted_at", Time.get_datetime_string_from_system(true) + "Z")
	if config.save(Settings.path) != OK:
		GlobalVariables.d_error("Failed to save the acceptance of the EULA", "GENERAL")
