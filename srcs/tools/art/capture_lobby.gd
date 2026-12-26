extends Node
## Renders the lobby (StartMenu) to PNG screenshots: every theme, desktop (16:9) and phone (20:9), the main
## screen with the server online / offline and each side panel. Also writes one overview image per size.
## Set UI_FONT=res://art/fonts/<font>.ttf to render with another font (comparing candidates) and
## UI_LANGS=it,en,es,fr,de,pt_BR to capture several languages (default: the current one).
## Needs a real window, so do not pass --headless. From the repository root:
##   godot --path srcs --resolution 640x360
##       res://tools/art/CaptureLobby.tscn -- <output dir> [shot,shot,...]
## UI_SIZES=phone limits the screen sizes, UI_TEXT_SIZE=2 forces a text size (Settings.TEXT_SCALES index),
## HD=1 renders 5/3 of the pixels (1920x1080 for desktop).
## No network is used: the server status is forced and "Play with a friend" is shown even without EOSG.
## The leaderboard shots show invented players.
## The "tutorial" shot plays the rink's tutorial route (one screenshot per move) through real key input.

const SIZES := {"desktop": Vector2i(1152, 648), "phone": Vector2i(1440, 648)}  # Logical viewport sizes (landscape)
const ONLINE := 1
const OFFLINE := 2
# name: [server status, panel to open ("" = none), logged in]
const SHOTS := {
	"main": [ONLINE, "", false],
	"main_skater": [ONLINE, "", false],  # Tutorial done, the skater on the snow
	"main_offline": [OFFLINE, "", false],
	"quick": [ONLINE, "quick", false],
	"friends": [ONLINE, "friends", false],
	"friends_notice": [ONLINE, "friends", false],  # The first time: Epic notice and EULA to accept
	"friends_notice_bottom": [ONLINE, "friends", false],
	"friends_hosting": [ONLINE, "friends", false],  # Room created: code and difficulty
	"online": [ONLINE, "online", true],
	"online_offline": [OFFLINE, "online", false],
	"account": [ONLINE, "account", false],
	"account_register": [ONLINE, "account", false],  # Registration form
	"account_stats": [ONLINE, "account", true],
	"account_unranked": [ONLINE, "account", true],  # The longest name, no Ranked score
	"account_delete": [ONLINE, "account", true],  # Delete account confirmation
	"options": [ONLINE, "options", false],
	"options_bottom": [ONLINE, "options", false],  # Scrolled to the end of the settings
	"language": [ONLINE, "language", false],
	"skin": [ONLINE, "skin", false],
	"info": [ONLINE, "info", false],
	"info_bottom": [ONLINE, "info", false],
	"credits": [ONLINE, "credits", false],
	"credits_bottom": [ONLINE, "credits", false],
	"licenses": [ONLINE, "licenses", false],
	"licenses_bottom": [ONLINE, "licenses", false],
	"leaderboard": [ONLINE, "leaderboard", true],  # Seventh, more players than the list shows
	"leaderboard_career": [ONLINE, "leaderboard", true],
	"leaderboard_first": [ONLINE, "leaderboard", true],  # The player is on the podium, with long names
	"leaderboard_ties": [ONLINE, "leaderboard", true],
	"leaderboard_few": [ONLINE, "leaderboard", true],  # Two players, the logged-in one without a score
	"leaderboard_empty": [ONLINE, "leaderboard", true],
	"leaderboard_logged_out": [ONLINE, "leaderboard", false],
	"leaderboard_loading": [ONLINE, "leaderboard", true],
	"leaderboard_error": [OFFLINE, "leaderboard", true],
	"tutorial": [ONLINE, "", false],
}
# Leaderboard shots: [username, skin, score], best first (invented). "leaderboard" and "leaderboard_logged_out" use DEFAULT
const LEADERBOARD_DEFAULT := [["Marta_ice", "yeti", 31], ["Nico", "kid", 27], ["pinguino88", "penguin", 24], ["Ghiaccio", "girl", 19],
	["Sofi", "girl", 16], ["Ruy", "penguin", 14], ["luigi", "kid", 12], ["Anouk", "yeti", 9], ["Bjorn_the_Skater_99", "kid", 7], ["Tea", "penguin", 2]]
const LEADERBOARDS := {
	"leaderboard_first": [["luigi", "kid", 31], ["Maximilian_Eislauf12", "yeti", 27], ["WWWWWWWWWWWWWWWWWWWW", "girl", 24], ["Bjorn_the_Skater_99", "penguin", 19]],
	"leaderboard_ties": [["Marta_ice", "yeti", 12], ["luigi", "kid", 12], ["Nico", "girl", 9], ["Sofi", "penguin", 9], ["Ruy", "kid", 9]],
	"leaderboard_few": [["Marta_ice", "yeti", 5], ["Nico", "girl", 2]],
	"leaderboard_empty": [],
}
const TUTORIAL_MOVES := ["ui_right", "ui_up", "ui_left", "ui_right", "ui_up", "ui_right"]  # Exit, then the hole
const SKATER_MOVES := ["ui_right", "ui_up", "ui_up", "ui_down"]  # Down to the snow: the skater looks at us
const OVERVIEW_SCALE := {"desktop": 0.5, "phone": 0.5}

var out_dir: String
var scale := 5.0 / 3.0 if OS.get_environment("HD") == "1" else 1.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else OS.get_user_data_dir()
	if OS.get_environment("UI_FONT") != "":  # Compare fonts: UI_FONT=res://art/fonts/<font>.ttf
		LobbyStyle.preview_font(OS.get_environment("UI_FONT"))
	var shots: Array = args[1].split(",") if args.size() > 1 else SHOTS.keys()
	var languages: Array = OS.get_environment("UI_LANGS").split(",", false)
	if languages.is_empty():
		languages = [LocalizationManager.current_language]
	var language_before: String = LocalizationManager.current_language
	if OS.get_environment("UI_TEXT_SIZE") != "":
		Settings._values.text_size = int(OS.get_environment("UI_TEXT_SIZE"))  # In memory only
	var size_names: Array = OS.get_environment("UI_SIZES").split(",", false)
	if size_names.is_empty():
		size_names = SIZES.keys()
	for language in languages:
		LocalizationManager.current_language = language  # Not saved: the real settings stay as they are
		for size_name in size_names:
			var images: Array[Image] = []
			for theme in ArtPalette.PALETTES:
				for shot in shots:
					images.append(await _capture(theme, size_name, shot, language))
			_save_overview(size_name, language, images, shots.size())
	LocalizationManager.current_language = language_before
	get_tree().quit()


func _capture(theme: String, size_name: String, shot: String, language: String) -> Image:
	var setup: Array = SHOTS[shot]
	ClientManager.is_logged_in = setup[2]
	ClientManager.user_data = {"username": "luigi", "mapsCompleted": 34, "bestScore": 12, "rank": 3} if setup[2] else {}
	if shot == "account_unranked":
		ClientManager.user_data = {"username": "Maximilian_Eislauf12", "mapsCompleted": 0, "bestScore": 0, "rank": null}
	var container := SubViewportContainer.new()  # Forwards the simulated key presses to the lobby
	var viewport := SubViewport.new()
	viewport.size = SIZES[size_name] * scale
	viewport.size_2d_override = SIZES[size_name]
	viewport.size_2d_override_stretch = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	container.add_child(viewport)
	add_child(container)
	var lobby: Control = load(GlobalVariables.start_menu_path).instantiate()
	lobby.theme_name = theme
	lobby.preview_status = setup[0]
	lobby.show_friends = true
	lobby.tutorial_done = shot == "main_skater"
	viewport.add_child(lobby)
	lobby.account_panel.refresh = func(): pass  # The sample user stays
	lobby.leaderboard_panel.fetch = _sample_leaderboard.bind(shot)
	if setup[1] != "":
		lobby.open_sheet(setup[1])
	if setup[1] == "friends":  # Whatever was accepted on this PC
		lobby.friends_menu._terms_accepted = not shot.begins_with("friends_notice")
		lobby.friends_menu._on_state_changed(FriendsSession.State.IDLE)
	if shot == "account_register":
		lobby.account_panel._show_form(false)
	elif shot == "leaderboard_career":
		lobby.leaderboard_panel.show_board("levels")
	elif shot == "account_delete":
		lobby.account_panel._show_delete_confirm()
	elif shot == "friends_hosting":
		FriendsSession.room_code = "K7QF2M"
		FriendsSession.difficulty = "hard"
		lobby.friends_menu._on_state_changed(FriendsSession.State.HOSTING)
	await get_tree().create_timer(1.2).timeout
	if shot.ends_with("_bottom"):
		var scroll: ScrollContainer = lobby._sheet_holder.get_parent()
		scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
		await get_tree().create_timer(0.3).timeout
	if shot == "main_skater":
		lobby.leave_menu()  # As below
		for move in SKATER_MOVES:
			_press(move)
			await get_tree().create_timer(1.6).timeout
	var image := await _save(viewport, "%s_%s_%s_%s" % [size_name, theme, language, shot])
	if shot == "friends_hosting":
		FriendsSession.room_code = ""
		FriendsSession.difficulty = ""
	if shot == "tutorial":
		lobby.leave_menu()  # With a gamepad connected the keys would move the menu
		for i in TUTORIAL_MOVES.size():
			_press(TUTORIAL_MOVES[i])
			await get_tree().create_timer(2.6).timeout
			image = await _save(viewport, "%s_%s_%s_tutorial_%d" % [size_name, theme, language, i + 1])
	container.queue_free()
	await get_tree().process_frame
	return image


func _press(action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)


func _sample_leaderboard(board: String, shot: String) -> Dictionary:
	"""What GameAPI would return, without "me": the panel works it out from the rows"""
	if shot == "leaderboard_loading":
		await get_tree().create_timer(2.0).timeout
	var rows := []
	for player in LEADERBOARDS.get(shot, LEADERBOARD_DEFAULT):
		rows.append({"username": player[0], "skin": player[1], LeaderboardPanel.BOARDS[board].score: player[2] * (3 if board == "levels" else 1)})
	if shot in ["leaderboard_few", "leaderboard_empty"]:
		ClientManager.user_data.bestScore = 0
	return {"success": shot != "leaderboard_error", "leaderboard": rows, "me": {}}


func _save(viewport: SubViewport, file_name: String) -> Image:
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var path := out_dir.path_join(file_name + ".png")
	image.save_png(path)
	print("Saved ", path)
	return image


func _save_overview(size_name: String, language: String, images: Array[Image], columns: int) -> void:
	"""One row per theme, one column per shot"""
	var cell := Vector2i(Vector2(SIZES[size_name]) * OVERVIEW_SCALE[size_name])
	var gap := 8
	var rows := ceili(images.size() / float(columns))
	var overview := Image.create(columns * (cell.x + gap) + gap, rows * (cell.y + gap) + gap, false, Image.FORMAT_RGBA8)
	overview.fill(Color("0b0f18"))
	for i in images.size():
		var image := images[i]
		image.convert(Image.FORMAT_RGBA8)
		image.resize(cell.x, cell.y, Image.INTERPOLATE_LANCZOS)
		overview.blit_rect(image, Rect2i(Vector2i.ZERO, cell), Vector2i(gap + (i % columns) * (cell.x + gap), gap + (i / columns) * (cell.y + gap)))
	var path := out_dir.path_join("overview_%s_%s.png" % [size_name, language])
	overview.save_png(path)
	print("Saved ", path)
