class_name EosOptions
extends RefCounted
# Options object for the IEOS singleton (EOSG GDExtension).
# IEOS reads every option with Object.get("name"), so a dictionary behind _get() is enough: missing
# keys read as null, which IEOS treats as 0 / false / no object. Missing STRING options would reach the
# SDK as "<null>" (Variant nil stringified), so callers must pass "" for every string option IEOS reads.
# Nested options are EosOptions too.

var _values: Dictionary

func _init(values: Dictionary = {}) -> void:
	_values = values

func _get(property: StringName) -> Variant:
	return _values.get(String(property))
