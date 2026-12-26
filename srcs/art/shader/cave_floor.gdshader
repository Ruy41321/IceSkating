shader_type canvas_item;
// The cave around a level (CaveFloor): facets of rock and ice, a snow bank against the outer walls and the light
// that comes from above (sunbeams by day, aurora by night). The channels of the texture are described in
// tools/art/cave_painter.gd; the colours come from ArtPalette.

uniform sampler2D cave_texture : repeat_enable, filter_linear_mipmap;
uniform vec4 dark : source_color;
uniform vec4 base : source_color;
uniform vec4 light : source_color;
uniform vec4 snow : source_color;
uniform vec4 snow_shade : source_color;
uniform vec4 far : source_color;       // What the distance fades to
uniform vec4 glow_a : source_color;    // Light from above: colour, alpha = strength
uniform vec4 glow_b : source_color;    // The light changes from glow_a to glow_b across the cave
uniform float far_strength = 0.8;
uniform float detail = 1.0;            // Lower: flatter, for the high-contrast setting
uniform float motion = 1.0;            // 0: still light and no glints, when the particles are off
uniform vec2 map_size;                 // Pixels, the map starts at (0, 0)
uniform float bank_width = 60.0;       // Average width of the snow bank; bank and light grow with the map

const float TEXTURE_SIZE = 512.0;
const float FAR_DISTANCE = 900.0;
const float LEDGE = 11.0;              // Height of the front face of the bank, like the walls
const vec2 BEAM = vec2(0.53, 0.85);    // Direction of the light on the floor, from the top left
const float GLINT_CELL = 90.0;

varying vec2 world_pos;

float map_distance(vec2 p) {
	return length(max(max(-p, p - map_size), 0.0));
}

// How far inside the snow bank a point is (negative: outside it)
float bank_depth(vec2 p) {
	float width = bank_width * (0.45 + 1.1 * texture(cave_texture, p / (bank_width * 22.0)).g);
	return width - map_distance(p);
}

// A few four-pointed glints that light up one at a time
float glints(vec2 p) {
	vec2 cell = floor(p / GLINT_CELL);
	vec3 random = fract(sin(vec3(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)), dot(cell, vec2(419.2, 371.9)))) * 43758.5453);
	vec2 d = abs(p - (cell + 0.15 + 0.7 * random.xy) * GLINT_CELL);
	float star = max(0.0, 1.0 - (d.x + d.y) / 7.0 - 6.0 * d.x * d.y / 49.0);
	return star * pow(max(sin(TIME * 1.3 + random.z * 40.0), 0.0), 12.0);
}

void vertex() {
	world_pos = VERTEX;
}

void fragment() {
	vec3 near_tex = texture(cave_texture, world_pos / TEXTURE_SIZE).rgb;
	// The same texture much larger and turned: hides the repetition
	vec3 wide_tex = texture(cave_texture, vec2(world_pos.y, -world_pos.x) / (TEXTURE_SIZE * 3.7)).rgb;

	// Rock and ice
	float shade = (near_tex.r - 0.5) + (wide_tex.r - 0.5) * 0.45 + (wide_tex.b - 0.5) * 0.5;
	shade *= detail;
	vec3 color = shade < 0.0 ? mix(base.rgb, dark.rgb, min(-shade * 2.6, 1.0)) : mix(base.rgb, light.rgb, min(shade * 2.6, 1.0));
	float dusting = near_tex.g * 0.55 + wide_tex.g * 0.55 + (near_tex.r - 0.5) * 0.12;
	color = mix(color, snow_shade.rgb, smoothstep(0.55, 0.85, dusting) * 0.6 * detail);

	// Snow bank: soft top, front face below its lower edges, shadow on the floor
	float depth = bank_depth(world_pos);
	float depth_above = bank_depth(world_pos - vec2(0.0, LEDGE));
	color *= 1.0 - 0.35 * smoothstep(-16.0, 0.0, max(depth, depth_above));
	color = mix(color, mix(dark.rgb, light.rgb, 0.45), smoothstep(-0.8, 0.8, depth_above));
	float relief = clamp((depth - depth_above) / LEDGE, -1.0, 1.0);  // Slopes that face the light are brighter
	vec3 bank = mix(snow_shade.rgb, snow.rgb, clamp(0.55 + relief * 0.45 + (near_tex.b - 0.5) * 0.3, 0.0, 1.0));
	bank = mix(snow.rgb, bank, smoothstep(0.0, 5.0, depth));  // Bright rim
	color = mix(color, bank, smoothstep(-0.8, 0.8, depth));

	float distance_to_map = map_distance(world_pos);
	color = mix(color, far.rgb, smoothstep(0.0, FAR_DISTANCE, distance_to_map) * far_strength);

	// Light from above: long soft streaks, only in some areas, that drift slowly
	float time = TIME * motion;
	vec2 along = vec2(dot(world_pos, vec2(BEAM.y, -BEAM.x)), dot(world_pos, BEAM)) / bank_width;
	float streaks = texture(cave_texture, vec2(along.x / 24.0 + time * 0.004, along.y / 240.0 + time * 0.002)).g;
	float area = texture(cave_texture, vec2(along.x / 58.0 - time * 0.0011, along.y / 116.0)).b;
	float glow = smoothstep(0.35, 0.85, streaks) * smoothstep(0.3, 0.7, area);
	vec4 glow_color = mix(glow_a, glow_b, smoothstep(0.35, 0.65, wide_tex.b));
	glow *= glow_color.a * detail * (1.0 - 0.5 * smoothstep(-0.8, 0.8, depth));  // Snow is already bright
	color = color * (1.0 - 0.35 * glow) + glow_color.rgb * glow * 1.3;
	color += glow_a.rgb * glints(world_pos) * 0.8 * motion * detail;

	// Shadow of the outer walls
	color *= 1.0 - 0.45 * smoothstep(20.0, 0.0, map_distance(world_pos - vec2(5.0, 8.0)));
	COLOR = vec4(color, 1.0);
}
