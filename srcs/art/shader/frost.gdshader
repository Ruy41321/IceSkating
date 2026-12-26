shader_type canvas_item;
// Frosted glass: the blurred screen behind a rounded rectangle (lobby panels). Set rect_size to the
// node's size so the corners match the panel's StyleBox radius.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float blur : hint_range(0.0, 5.0) = 3.0;
uniform vec2 rect_size = vec2(100.0, 100.0);
uniform float radius = 22.0;

void fragment() {
	vec2 q = abs((UV - 0.5) * rect_size) - rect_size * 0.5 + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	float scale = 1.0 / (rect_size.x * length(vec2(dFdx(UV.x), dFdy(UV.x))));  // Screen pixels per UI pixel
	// The same blur at every resolution: each mip level halves it
	COLOR = vec4(textureLod(screen_texture, SCREEN_UV, blur + log2(scale)).rgb, clamp(0.5 - d * scale, 0.0, 1.0));
}
