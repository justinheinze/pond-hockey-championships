shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Shoveled pond ice: thick frozen lake slab with parallax subsurface cracks
// and trapped bubbles, dark clear pockets, milky frost, snow residue toward
// the banks, rough painted centre line, and grazing winter sheen.

uniform sampler2D grooves_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D seal : source_color, repeat_disable, filter_linear_mipmap_anisotropic;
uniform float goal_x;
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
	float milk = clamp(0.12 + cloud * 0.49 + fine * 0.24 + frost * 0.10, 0.0, 1.0);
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
	// Uneven windrows left along the last pass of the shovel. Keep the
	// centre lane clear, including the sightline behind each wooden goal.
	float rim = edge + 0.48*(fine-0.5) + 0.23*(frost-0.5);
	float ridge = 1.0 - smoothstep(0.015, 0.082, abs(rim - 0.39));
	float drift = (1.0 - smoothstep(0.0, 1.35, rim))*smoothstep(0.38, 0.75, fine*0.58 + frost*0.42);
	float dust = clamp((1.0 - smoothstep(0.0, 0.68, rim))*0.72 + drift*0.56 + ridge*0.23, 0.0, 1.0);
	float shadow = 1.0 - smoothstep(0.0, 0.38, edge);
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

	// Shallow paint under worn ice. Fade the lines into the plowed edges.
	float wear = (0.43 + fine*0.31 + frost*0.29) * (1.0 - dust);
	float scuff = texture(cloud_noise, p * vec2(1.8, 5.6)).r;
	wear *= 0.74 + 0.26 * smoothstep(0.24, 0.58, scuff);
	float radius = length(p);
	float stripe = (1.0 - smoothstep(0.085, 0.119, abs(p.x))) * step(3.38, radius);
	float ring = 1.0 - smoothstep(0.042, 0.074, abs(radius - 3.35));
	vec2 dot_pos = abs(p) - vec2(goal_x * 0.66, rink_half.y * 0.48);
	float spot = 1.0 - smoothstep(0.19, 0.225, length(dot_pos));
	float circle = 1.0 - smoothstep(0.024, 0.058, abs(length(dot_pos) - 2.45));
	float goal_line = (1.0 - smoothstep(0.028, 0.058, abs(abs(p.x)-goal_x))) * (1.0 - smoothstep(2.3,2.4,abs(p.y)));
	float paint = max(max(stripe, ring), max(goal_line, max(spot, circle * 0.74)));
	col = mix(col, paint_color, wear * paint * 0.81);
	vec4 crest = texture(seal, p / 6.22 + 0.5);
	col = mix(col, crest.rgb, crest.a * wear * 0.85);
	// Two independent sets of old cuts break up reflected silhouettes.
	float line = texture(grooves_map, p / 9.4).r;
	float scar = texture(grooves_map, mat2(vec2(0.8,-0.6),vec2(0.6,0.8)) * p / 14.0).r;
	// Stopping lanes just in front of the net get chewed up first.
	vec2 slot = (abs(p) - vec2(goal_x - 1.65, 0.0)) / vec2(3.15, 3.25);
	float traffic = 1.0 - smoothstep(0.1, 1.08, length(slot) + 0.34*(fine-0.5));
	traffic += 0.44 * (1.0 - smoothstep(0.32, 2.9, abs(length(dot_pos)-2.0)));
	float skate_turns = texture(grooves_map, (p.yx + vec2(2.3, 4.7)) / 5.4).r;
	float scour = clamp((line + scar) * 2.2 + traffic * (skate_turns * 3.8 + scuff * 0.22), 0.0, 1.0);
	float clean = (1.0-dust)*(1.0-scour);
	col = mix(col, vec3(0.91,0.95,0.99), (0.13 + 0.08*traffic)*scour);
	col *= vec3(1.0) - shadow * vec3(0.31,0.24,0.16);
	ALBEDO = col + 0.031 * (frost-0.5);
	NORMAL_MAP = vec3(0.5 + (vec2(fine,frost)-0.5)*0.024 + vec2(line,-scar)*0.095,1.0);
	ROUGHNESS = clamp(0.105 + 0.12*milk + 0.26*scour + 0.64*dust,0.0,1.0);
	SPECULAR = 0.54;
	CLEARCOAT = clean * 0.46;
	CLEARCOAT_ROUGHNESS = 0.18;
}
