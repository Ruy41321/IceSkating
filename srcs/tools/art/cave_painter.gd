class_name CavePainter
extends RefCounted
## Paints the seamless texture of the cave floor around the levels, used by tools/art/generate_tiles.gd.
## It has no colours: cave_floor.gdshader mixes the ones of the current theme (ArtPalette) from its channels.
##   red: shade of the rock and ice facets (0.5 = flat), green: where snow settles, blue: large soft variation

const SIZE := 512
const LARGE_FACETS := 5  # Per side
const SMALL_FACETS := 13
const CRACK_WIDTH := 4.0


static func paint() -> Image:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var large := _facets(LARGE_FACETS, 11)
	var small := _facets(SMALL_FACETS, 23)
	var snow := _soft_noise(5, 31)
	var soft := _soft_noise(3, 47)
	for y in SIZE:
		for x in SIZE:
			var at := Vector2(x, y)
			var shade := 0.5 + _facet_shade(large, LARGE_FACETS, at) + 0.4 * _facet_shade(small, SMALL_FACETS, at)
			image.set_pixel(x, y, Color(shade, snow.get_pixel(x, y).r, soft.get_pixel(x, y).r))
	return image


static func _facets(count: int, rng_seed: int) -> Array:
	"""count x count facets: [centre in pixels, tilt], one per square of a grid that wraps around"""
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var facets := []
	for y in count:
		for x in count:
			var center := (Vector2(x, y) + Vector2(rng.randf_range(0.1, 0.9), rng.randf_range(0.1, 0.9))) * SIZE / count
			facets.append([center, Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.3, 1.0)])
	return facets


static func _facet_shade(facets: Array, count: int, at: Vector2) -> float:
	"""Brightness of the facet under the pixel: flat tilt, soft gradient, bright upper left edge and dark crack"""
	var cell_size := float(SIZE) / count
	var cell := Vector2i(at / cell_size)
	var nearest := INF
	var second := INF
	var from_center := Vector2.ZERO
	var to_neighbour := Vector2.ZERO
	var tilt := Vector2.ZERO
	for y in range(cell.y - 1, cell.y + 2):
		for x in range(cell.x - 1, cell.x + 2):
			var facet: Array = facets[posmod(y, count) * count + posmod(x, count)]
			var wrap := Vector2(floori(float(x) / count), floori(float(y) / count)) * SIZE
			var offset: Vector2 = at - facet[0] - wrap
			var distance := offset.length()
			if distance < nearest:
				second = nearest
				to_neighbour = from_center
				nearest = distance
				from_center = offset
				tilt = facet[1]
			elif distance < second:
				second = distance
				to_neighbour = offset
	var light := Vector2(-0.6, -0.8)  # From the top left, like the walls
	var edge := second - nearest
	var edge_side := (from_center - to_neighbour).normalized().dot(light)  # 1: edge that faces the light
	var shade := 0.2 * tilt.dot(light) + 0.12 * from_center.dot(tilt) / cell_size
	shade += 0.14 * edge_side * smoothstep(CRACK_WIDTH * 3.0, CRACK_WIDTH, edge)
	return shade - 0.2 * smoothstep(CRACK_WIDTH, 0.0, edge)


static func _soft_noise(frequency: int, noise_seed: int) -> Image:
	"""Seamless cloudy noise, about `frequency` blobs per side, stretched to the full 0-1 range"""
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.frequency = float(frequency) / SIZE
	noise.fractal_octaves = 2
	return noise.get_seamless_image(SIZE, SIZE)
