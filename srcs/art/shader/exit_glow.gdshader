shader_type canvas_item;
// Exit tile (E): the light at the top of the stairs pulses and glints climb the steps towards it.

uniform vec4 glow_color : source_color = vec4(1.0, 0.9, 0.55, 1.0);

void fragment() {
	vec4 c = COLOR;
	vec2 pixel = floor(fract(UV / (TEXTURE_PIXEL_SIZE * 32.0)) * 32.0);  // 0-31 inside the tile
	float stair = floor((30.0 - pixel.y) / 5.0);  // Same steps as TilePainter._stairs_up()
	float on_steps = step(8.0, pixel.x) * step(pixel.x, 23.0) * step(pixel.y, 30.0);
	float height = 1.0 - pixel.y / 31.0;
	float pulse = 0.5 + 0.5 * sin(TIME * 3.0);
	float glint = pow(0.5 + 0.5 * sin(TIME * 4.0 - stair * 1.25), 6.0);  // One whole step at a time
	c.rgb += glow_color.rgb * on_steps * ((0.05 + 0.20 * pulse) * height * height + 0.22 * glint);
	COLOR = c;
}
