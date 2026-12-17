shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Shoveled pond ice: dark clear ice with milky patches, pressure cracks,
// snow residue toward the banks and a rough painted centre line.

uniform vec2 rink_half = vec2(22.0, 11.0);
uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D crack_noise : repeat_enable, filter_linear_mipmap;
uniform vec3 deep_color : source_color = vec3(0.27, 0.47, 0.59);
uniform vec3 milky_color : source_color = vec3(0.64, 0.79, 0.85);
uniform vec3 paint_color : source_color = vec3(0.72, 0.10, 0.10);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float cloud = texture(cloud_noise, p * 0.035).r;
	float fine = texture(cloud_noise, p * 0.21 + vec2(3.7, 1.3)).r;
	float milk = smoothstep(0.35, 0.8, cloud) * 0.6 + fine * 0.15;
	vec3 col = mix(deep_color, milky_color, milk);

	// Bend the crack pattern so it doesn't read as a tidy honeycomb.
	vec2 bend = vec2(texture(cloud_noise, p * 0.017).r, texture(cloud_noise, p * 0.017 + vec2(0.41, 0.73)).r) - 0.5;
	vec2 q = p + bend * 9.0;
	float wide = 1.0 - smoothstep(0.0, 0.016, texture(crack_noise, q * 0.028).r);
	float hair = 1.0 - smoothstep(0.0, 0.010, texture(crack_noise, q * 0.11 + vec2(9.1, 4.4)).r);
	float crack = clamp(wide * 0.22 + hair * 0.07, 0.0, 0.45) * (0.4 + cloud * 0.9);
	col = mix(col, vec3(0.80, 0.89, 0.94), crack);

	vec2 to_edge = rink_half - abs(p);
	float edge = min(to_edge.x, to_edge.y);
	float dust = clamp((1.0 - smoothstep(0.0, 1.7, edge)) * (0.45 + fine * 0.7), 0.0, 0.92);
	col = mix(col, vec3(0.90, 0.94, 0.98), dust);

	float stripe = 1.0 - smoothstep(0.10, 0.15, abs(p.x));
	float ring = 1.0 - smoothstep(0.045, 0.085, abs(length(p) - 3.35));
	float spot = 1.0 - smoothstep(0.28, 0.33, length(p));
	float paint = max(max(stripe, spot), ring * 0.7) * (0.5 + fine * 0.45) * (1.0 - dust);
	col = mix(col, paint_color, paint * 0.8);

	// Fine crossed skate scratches catch the low winter light.
	vec2 grain = vec2(p.x + 0.43 * p.y, p.y - 0.32 * p.x);
	float scuff = texture(cloud_noise, grain * vec2(0.07, 1.7)).r;
	ALBEDO = col + 0.042 * (scuff - 0.5);
	ROUGHNESS = mix(0.07, 0.55, clamp(scuff * 0.26 + milk * 0.36 + dust + crack * 0.4, 0.0, 1.0));
	SPECULAR = 0.6;
}
