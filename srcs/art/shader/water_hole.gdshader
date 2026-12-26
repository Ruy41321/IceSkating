shader_type canvas_item;
// Hole tile (B): rings rippling outwards on the water inside the hole.

uniform vec4 ripple_color : source_color = vec4(0.6, 0.85, 1.0, 0.35);
uniform float water_radius = 0.30;  // fraction of the tile

void fragment() {
	vec4 c = COLOR;
	vec2 tile_uv = TEXTURE_PIXEL_SIZE * 32.0;
	float d = length(fract(UV / tile_uv) - 0.5);
	float ring = smoothstep(0.8, 1.0, sin(d * 70.0 - TIME * 3.0)) * smoothstep(water_radius, water_radius * 0.4, d);
	c.rgb = mix(c.rgb, ripple_color.rgb, ring * ripple_color.a);
	COLOR = c;
}
