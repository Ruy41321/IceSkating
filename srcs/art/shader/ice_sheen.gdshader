shader_type canvas_item;
// Ice tiles (G, D): slow low-frequency brightness variation and a sheen band sweeping diagonally
// across the whole rink. Works in world space, so neighbouring tiles line up.

uniform vec4 sheen_color : source_color = vec4(1.0, 1.0, 1.0, 0.45);
uniform float sheen_speed = 70.0;      // pixels per second
uniform float sheen_spacing = 520.0;   // pixels between two bands
uniform float sheen_width = 22.0;      // pixels

varying vec2 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 c = COLOR;
	c.rgb *= 0.93 + 0.14 * value_noise(world_pos / 96.0);
	float d = mod(world_pos.x + world_pos.y - mod(TIME * sheen_speed, sheen_spacing), sheen_spacing);
	float band = smoothstep(sheen_width, 0.0, abs(d - sheen_width)) * 0.7
			+ smoothstep(3.0, 0.0, abs(d - sheen_width * 2.8)) * 0.5;
	c.rgb = mix(c.rgb, sheen_color.rgb, band * sheen_color.a);
	COLOR = c;
}
