extends "res://global_script/game_api.gd"
# GameAPI replacement for login_validation.gd: a slow token check that accepts "token-<username>".

func verify_token(token: String) -> Dictionary:
	await get_tree().create_timer(1.0).timeout
	var user = {"id": 7, "username": token.trim_prefix("token-"), "bestScore": 0, "mapsCompleted": 0}
	return {"success": true, "code": 200, "error": "", "data": {"valid": true, "user": user}}
