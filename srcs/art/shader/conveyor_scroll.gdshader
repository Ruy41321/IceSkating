shader_type canvas_item;
// Conveyor tiles (1-4): scrolls the tile's own texture inside its 32x32 atlas cell.
// The painted pattern repeats every 16 px along the belt, so the loop is seamless.

uniform vec2 direction = vec2(1.0, 0.0);  // belt direction, screen space
uniform float speed = 0.75;               // tiles per second

void fragment() {
	vec2 tile_uv = TEXTURE_PIXEL_SIZE * 32.0;
	vec2 local = fract(UV / tile_uv);
	vec2 cell_origin = UV - local * tile_uv;
	vec2 shifted = fract(local - direction * fract(TIME * speed));
	COLOR = texture(TEXTURE, cell_origin + shifted * tile_uv);
}
