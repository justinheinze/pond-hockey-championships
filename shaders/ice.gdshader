shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Shoveled pond ice: thick frozen lake slab with parallax subsurface cracks
// and trapped bubbles, dark clear pockets, milky frost, snow residue toward
// the banks, rough painted centre line, and grazing winter sheen.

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
	float frost = texture(cloud_noise, p * 1.65).r;
	float milk = smoothstep(0.24, 0.88, cloud) * 0.39 + fine * 0.23 + frost * 0.13;
	vec3 col = mix(deep_color, milky_color, milk);

	// Slight contrast deepening in clearest glass-ice pockets.
	float clear_pocket = 1.0 - smoothstep(0.18, 0.62, milk);
	col = mix(col, deep_color * 0.84, clear_pocket * 0.32);

	// Snell's-law refraction into the frozen slab (ice IOR ~ 1.31) for parallax depth.
	vec3 view_w = normalize(world_pos - CAMERA_POSITION_WORLD);
	vec3 refr = refract(view_w, vec3(0.0, 1.0, 0.0), 0.763);
	vec2 parallax = refr.xz / min(-0.22, refr.y);

	vec2 to_edge = rink_half - abs(p);
	float edge = min(to_edge.x, to_edge.y);
	float dust = (1.0 - smoothstep(0.0, 1.6, edge + 0.56 * (frost - 0.5))) * (0.35 + fine * 0.65);
	float clarity = clamp((1.0 - dust) * (1.0 - milk * 0.58), 0.0, 1.0);

	// Bend the crack pattern so it doesn't read as a tidy honeycomb.
	vec2 bend = vec2(texture(cloud_noise, p * 0.017).r, texture(cloud_noise, p * 0.017 + vec2(0.41, 0.73)).r) - 0.5;
	vec2 q = p + bend * 9.0;

	// Subsurface deep pressure fractures shifted by parallax inside the slab.
	vec2 q_deep = q + parallax * 0.28;
	float deep_wide = 1.0 - smoothstep(0.0, 0.022, texture(crack_noise, q_deep * 0.028).r);
	float deep_crack = deep_wide * 0.24 * (0.45 + cloud * 0.75) * clarity;
	vec3 deep_tint = mix(deep_color * 0.68, vec3(0.66, 0.84, 0.94), 0.55);
	col = mix(col, deep_tint, deep_crack);

	// Trapped frozen lake bubbles suspended at two subsurface depths.
	vec2 b1 = (p + parallax * 0.14) * 0.85;
	vec2 b2 = (p + parallax * 0.30) * 0.62 + vec2(5.3, 2.7);
	float bubble_a = smoothstep(0.76, 0.88, texture(cloud_noise, b1).r) * smoothstep(0.55, 0.80, texture(crack_noise, b1 * 0.75).r);
	float bubble_b = smoothstep(0.74, 0.86, texture(cloud_noise, b2).r) * smoothstep(0.50, 0.78, texture(crack_noise, b2 * 0.8).r);
	float bubbles = clamp(bubble_a * 0.24 + bubble_b * 0.16, 0.0, 0.30) * clarity;
	col = mix(col, milky_color + vec3(0.14), bubbles);

	// Surface pressure cracks.
	float wide = 1.0 - smoothstep(0.0, 0.016, texture(crack_noise, q * 0.028).r);
	float hair = 1.0 - smoothstep(0.0, 0.010, texture(crack_noise, q * 0.11 + vec2(9.1, 4.4)).r);
	float crack = clamp(wide * 0.22 + hair * 0.07, 0.0, 0.45) * (0.4 + cloud * 0.9);
	col = mix(col, vec3(0.80, 0.89, 0.94), crack);

	col = mix(col, vec3(0.90, 0.94, 0.98), dust);

	float stripe = 1.0 - smoothstep(0.10, 0.15, abs(p.x));
	float ring = 1.0 - smoothstep(0.045, 0.085, abs(length(p) - 3.35));
	float spot = 1.0 - smoothstep(0.28, 0.33, length(p));
	float paint = max(max(stripe, spot), ring * 0.7) * (0.5 + fine * 0.45) * (1.0 - dust);
	col = mix(col, paint_color, paint * 0.8);

	// Older cuts catch a little light below the fresh tracks. Bend two
	// crossing sets of fine grooves with the broad variations in the ice.
	vec2 grain = p + 0.29 * bend;
	vec2 cross_grain = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * grain;
	float grooves = texture(cloud_noise, vec2(grain.x * 0.11, (grain.y + 0.3 * grain.x) * 4.5)).r;
	float cuts = texture(cloud_noise, cross_grain * vec2(0.16, 5.2)).r;
	float scuff = smoothstep(0.61, 0.84, max(grooves, cuts));

	// Grazing-angle winter Fresnel sheen over clear ice lanes.
	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 3.6);
	float clean_ice = clamp(1.0 - dust - scuff * 0.45 - milk * 0.32, 0.0, 1.0);
	vec3 sheen = vec3(0.10, 0.13, 0.17) * fresnel * clean_ice * 0.45;

	ALBEDO = col + 0.065 * scuff + 0.024 * (frost - 0.5) + sheen;
	NORMAL_MAP = vec3(0.5 + (vec2(grooves, cuts) - 0.5) * 0.048, 1.0);
	ROUGHNESS = mix(0.085, 0.58, clamp(scuff * 0.28 + milk * 0.43 + dust + crack * 0.4, 0.0, 1.0));
	SPECULAR = 0.58;
	CLEARCOAT = clean_ice * 0.34;
	CLEARCOAT_ROUGHNESS = 0.15;
}
