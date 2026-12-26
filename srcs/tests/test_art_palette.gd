extends RefCounted
# Day/night theme selection by local hour (ArtPalette). Run through tests/run_tests.gd.

var failures := 0

func run() -> int:
	for hour in 24:
		var expected := ArtPalette.DAY_THEME if hour >= 6 and hour < 18 else ArtPalette.NIGHT_THEME
		if ArtPalette.theme_for_hour(hour) != expected:
			failures += 1
			print("  FAIL: hour ", hour, " -> ", ArtPalette.theme_for_hour(hour))
	for theme in [ArtPalette.DAY_THEME, ArtPalette.NIGHT_THEME]:
		if not ResourceLoader.exists(ArtPalette.FLOOR_TEXTURE % theme) or not ResourceLoader.exists(ArtPalette.WALL_TEXTURE % theme):
			failures += 1
			print("  FAIL: missing tile atlases for theme ", theme)
	return failures
