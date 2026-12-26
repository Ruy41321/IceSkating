shader_type canvas_item;
// Full-screen vignette: darkens the screen corners with the background tint.

uniform vec4 tint : source_color = vec4(0.03, 0.06, 0.14, 1.0);
uniform float strength = 0.55;

void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.0, 0.85);
	COLOR = vec4(tint.rgb, smoothstep(0.30, 0.75, length(p)) * strength);
}
