class_name RoomCode
# Short human-friendly room codes for friends mode: 6 characters without look-alikes (no 0/O, 1/I/L),
# so a code read aloud or typed on a phone is hard to get wrong. ~887 million combinations.

const ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const LENGTH = 6

static func generate() -> String:
	var code = ""
	for i in LENGTH:
		code += ALPHABET[randi() % ALPHABET.length()]
	return code

static func normalize(text: String) -> String:
	"""Uppercase and strip spaces/dashes, so 'abc-123' or ' ab c12 3' are accepted"""
	return text.strip_edges().to_upper().replace(" ", "").replace("-", "")

static func is_valid(code: String) -> bool:
	if code.length() != LENGTH:
		return false
	for ch in code:
		if not ALPHABET.contains(ch):
			return false
	return true
