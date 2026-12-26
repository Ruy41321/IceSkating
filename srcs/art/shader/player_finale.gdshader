shader_type canvas_item;
// The player at the end of a level (PlayerFinale): cut at the surface of the water, or fading into the light.

uniform float waterline = 1.0;  // Fraction of the frame, from its top: what is below is under water
uniform vec4 light_color : source_color = vec4(1.0);
uniform float light = 0.0;

void fragment() {
	COLOR.rgb = mix(COLOR.rgb, light_color.rgb, light);
	COLOR.a *= 1.0 - smoothstep(waterline - 0.01, waterline, UV.y);
}
