extends Node
## Renders the in-game HUD and menu (OptionPanel) inside a real Training level to PNG screenshots: both
## themes, desktop (16:9) and phone (20:9) window sizes, every menu state. Also writes one overview per size.
## Set UI_FONT=res://art/fonts/<font>.ttf to render with another font (comparing candidates) and
## UI_LANGS=it,en,es,fr,de,pt_BR to capture several languages (default: the current one).
## "hud_contrast" turns on the high-contrast tiles, "hud_friends" shows the friends-mode HUD (difficulty) and
## "intro_*" are frames of the opening of a level, "free_*" the camera zoomed out, dragged away, and with the camera
## button on,
## "end_*" the end of a match in every mode ("end_ranked_offline": no answer from the leaderboard),
## "loading" is the loading screen shown while a Training map is generated.
## Needs a real window, so do not pass --headless. From the repository root:
##   godot --path srcs --resolution 640x360
##       res://tools/art/CaptureIngameUi.tscn -- <output dir> [shot,shot,...]
## UI_SIZES=phone limits the screen sizes, UI_TEXT_SIZE=2 forces a text size, HD=1 renders 5/3 of the pixels
## (1920x1080 for desktop).
## Ranked and online shots fake the mode (no network): the level is a Training one.

const SIZES := {"desktop": Vector2i(1152, 648), "phone": Vector2i(1440, 648)}
const SHOTS := ["hud", "hud_ranked", "pause", "volume", "confirm_retry", "confirm_exit", "end_win", "end_lose",
	"end_win_ranked", "end_lose_ranked", "end_lose_ranked_life", "end_ranked_offline", "end_win_friends", "end_guest", "hud_friends", "hud_contrast", "intro_exit", "intro_overview",
	"free_out", "free_in", "free_locked", "loading"]
const MAP := [
	"MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM",
	"MGGGGGGGMTGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGEGM",
	"MGGGDDDGGGGGGG1GGGGGGGGGMMMGGGGGGGGGGGGGGGGGGGGGGM",
	"MGMMMGGGBGGGGG2GGMMGGGGGGGGGGGTGGGGGGGGBGGGGGGGGGM",
	"MGMGGGGGGGGGGG3GGMGGGGGGGGGGGGGGGGGGGGGGGGGGMMGGGM",
	"MGGGGTGGDGGGGG4GGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGMMGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGMMMGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGIGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGMGGGGGGGGGGDDGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGTGGGGGGGGGGGGGGGGGGGGMMGGGGGGGGGGGGGM",
	"MGGGGBGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGMMMGGGGGGGGGGGGGGGGGGTGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGTGGGGGGGMMGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGM",
	"MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM",
]
const LEADERBOARD := [["Marta_ice", 31], ["Nico", 27], ["Ruy", 14], ["luigi", 11], ["Anouk", 9]]  # Invented players
const OVERVIEW_SCALE := 0.4

var out_dir: String
var scale := 5.0 / 3.0 if OS.get_environment("HD") == "1" else 1.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else OS.get_user_data_dir()
	if OS.get_environment("UI_FONT") != "":  # Compare fonts: UI_FONT=res://art/fonts/<font>.ttf
		LobbyStyle.preview_font(OS.get_environment("UI_FONT"))
	var shots: Array = args[1].split(",") if args.size() > 1 else SHOTS
	Settings.path = "user://capture_ingame_ui.cfg"  # The camera saves its zoom: leave the real settings alone
	LevelManager.play_always_with_main_map = true  # No background map generation
	ClientManager.user_data = {"username": "luigi", "mapsCompleted": 34, "bestScore": 11}
	ClientManager.is_logged_in = true
	var languages: Array = OS.get_environment("UI_LANGS").split(",", false)
	if languages.is_empty():
		languages = [LocalizationManager.current_language]
	var size_names: Array = OS.get_environment("UI_SIZES").split(",", false)
	if size_names.is_empty():
		size_names = SIZES.keys()
	var language_before: String = LocalizationManager.current_language
	for language in languages:
		LocalizationManager.current_language = language  # Not saved: the real settings stay as they are
		for size_name in size_names:
			var images: Array[Image] = []
			for theme in ArtPalette.PALETTES:
				for shot in shots:
					images.append(await _capture(theme, size_name, shot, language))
			_save_overview(size_name, language, images, shots.size())
	LocalizationManager.current_language = language_before
	ArtPalette.theme_override = ""
	get_tree().quit()


func _capture(theme: String, size_name: String, shot: String, language: String) -> Image:
	ArtPalette.theme_override = theme
	if shot == "loading":
		return await _capture_loading(size_name, theme, language)
	Settings._values.high_contrast = shot == "hud_contrast"  # In memory only
	if OS.get_environment("UI_TEXT_SIZE") != "":
		Settings._values.text_size = int(OS.get_environment("UI_TEXT_SIZE"))
	Settings._values.level_intro = shot.begins_with("intro")
	PlayerCam._last_intro_map = []  # Same map in every shot
	ClientManager.is_friends_session = shot.ends_with("friends")
	FriendsSession.difficulty = "medium" if shot.ends_with("friends") else ""
	var online := shot.contains("ranked") or shot in ["end_guest", "end_win_friends"]
	LevelManager.is_ranked_mode = shot.contains("ranked")
	LevelManager.bonus_life_amount = 0 if shot == "end_lose_ranked" else 1
	ClientManager.friends_levels_completed = 3
	ClientManager.is_host = shot != "end_guest"
	MapManager.set_map_grid(MAP.duplicate())
	var tilemap: LevelTileMap = load(GlobalVariables.tilemap_path).instantiate()
	LevelManager.player_spawn_position = tilemap.build(MapManager.get_map_grid())
	LevelManager.tilemap = tilemap

	get_window().borderless = true  # With a title bar Windows makes it smaller than the screen
	get_window().size = SIZES[size_name] * scale
	await get_tree().process_frame
	Settings._values.camera_zoom = 1.0
	var level: Node = load(GlobalVariables.level_offline_path).instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = self if online else level  # Online modes: the panel must not see a LevelOffline
	var panel: OptionPanel = LevelManager.option_panel
	panel.current_scene = get_tree().current_scene
	panel.fetch_ranked = _sample_leaderboard.bind(shot != "end_ranked_offline")
	LevelManager.current_moves_count = 7
	panel.update_all_texts()
	await get_tree().create_timer(0.8).timeout

	var camera: PlayerCam = get_viewport().get_camera_2d()
	match shot:
		"intro_overview":
			await get_tree().create_timer(PlayerCam.INTRO_TRAVEL / 2.0).timeout
		"free_out":
			camera._explore(Vector2.ZERO, Vector2.ZERO, 0.1)
		"free_in":
			camera._explore(Vector2(300, 300), Vector2(900, 400), 1.8)
		"free_locked":
			panel._camera_button.button_pressed = true
			camera._explore(Vector2(900, 300), Vector2(300, 400), 0.8)
		"pause":
			panel._pause_button.pressed.emit()  # The HUD button opens the menu
		"volume":
			panel.display_option_panel()
			panel.volume_button.pressed.emit()
		"confirm_retry":
			panel.display_option_panel()
			panel.retry_button.pressed.emit()
		"confirm_exit":
			panel.display_option_panel()
			panel.back_button.pressed.emit()
		"end_win", "end_win_ranked", "end_ranked_offline", "end_win_friends", "end_guest":
			panel.display_end_game(true, 12)
		"end_lose", "end_lose_ranked", "end_lose_ranked_life":
			panel.display_end_game(false, 12)
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := out_dir.path_join("%s_%s_%s_%s.png" % [size_name, theme, language, shot])
	image.save_png(path)
	print("Saved ", path)
	get_tree().current_scene = self
	GlobalVariables.is_option_panel_open = false
	Settings.load_settings()
	ClientManager.is_friends_session = false
	FriendsSession.difficulty = ""
	level.queue_free()
	await get_tree().process_frame
	return image


func _sample_leaderboard(success: bool) -> Dictionary:
	"""What GameAPI would return, without "me": the goal is worked out from the rows"""
	return {"success": success, "me": {}, "leaderboard": LEADERBOARD.map(func(player): return {"username": player[0], "best_score": player[1]})}


func _capture_loading(size_name: String, theme: String, language: String) -> Image:
	"""The loading screen as it looks while a map is generated (preview: no map is generated)"""
	get_window().borderless = true  # With a title bar Windows makes it smaller than the screen
	get_window().size = SIZES[size_name] * scale
	var loading: Control = load(GlobalVariables.loading_screen_path).instantiate()
	loading.preview = true
	loading.tip_key = "lobby_hint_fragile"
	get_tree().root.add_child(loading)
	await get_tree().create_timer(0.9).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := out_dir.path_join("%s_%s_%s_loading.png" % [size_name, theme, language])
	image.save_png(path)
	print("Saved ", path)
	loading.queue_free()
	await get_tree().process_frame
	return image


func _save_overview(size_name: String, language: String, images: Array[Image], columns: int) -> void:
	"""One row per theme, one column per shot"""
	var cell := Vector2i(Vector2(SIZES[size_name]) * OVERVIEW_SCALE)
	var gap := 8
	var rows := ceili(images.size() / float(columns))
	var overview := Image.create(columns * (cell.x + gap) + gap, rows * (cell.y + gap) + gap, false, Image.FORMAT_RGBA8)
	overview.fill(Color("0b0f18"))
	for i in images.size():
		var image := images[i]
		image.convert(Image.FORMAT_RGBA8)
		image.resize(cell.x, cell.y, Image.INTERPOLATE_LANCZOS)
		overview.blit_rect(image, Rect2i(Vector2i.ZERO, cell), Vector2i(gap + (i % columns) * (cell.x + gap), gap + (i / columns) * (cell.y + gap)))
	var path := out_dir.path_join("overview_ingame_%s_%s.png" % [size_name, language])
	overview.save_png(path)
	print("Saved ", path)
