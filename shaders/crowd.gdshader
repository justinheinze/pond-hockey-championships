shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// GPU vertex-animated pond hockey spectators: subtle cold-weather idle sway,
// mitten waves, stick pumps, and out-of-phase goal jumps when `cheer > 0`.
// INSTANCE_CUSTOM: r=phase, g=base_y, b=part_flag (-1 face, 0 body, 1 arm/prop), a=seed.

uniform float cheer = 0.0;

varying vec3 local_p;
varying vec3 world_p;
varying float fan_seed;
varying float part_flag;
varying float base_y_v;

void vertex() {
	local_p = VERTEX;
	world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = INSTANCE_CUSTOM.r;
	float base_y = INSTANCE_CUSTOM.g;
	base_y_v = base_y;
	part_flag = INSTANCE_CUSTOM.b;
	fan_seed = INSTANCE_CUSTOM.a;

	float h = clamp(world_p.y - base_y, 0.0, 2.3);
	float sway = sin(TIME * (1.45 + fan_seed * 0.90) + phase) * 0.036 * h;
	float chill_bob = max(0.0, sin(TIME * (2.55 + fan_seed * 1.15) + phase * 1.7)) * 0.018 * smoothstep(0.18, 0.55, h);
	// Anchor coat sleeves & held sticks near the shoulder through a wave or goal pump.
	float free_hand = max(0.0, part_flag) * smoothstep(1.00, 1.55, h);
	float wave_x = free_hand * sin(TIME * (4.20 + fan_seed * 1.80) + phase) * 0.058;
	float hop = abs(sin(TIME * (7.60 + fan_seed * 2.60) + phase * 2.3)) * 0.28 * cheer;
	float arm_lift = free_hand * (0.16 + 0.08 * sin(TIME * 11.4 + phase)) * cheer;

	vec3 disp = vec3(sway + wave_x, chill_bob + hop + arm_lift, sway * 0.35);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * disp;
}

void fragment() {
	vec3 col = COLOR.rgb;
	if (part_flag < -0.5) {
		// Low-res spectator face mesh: smooth warm winter skin with soft cold flush.
		ALBEDO = col;
		ROUGHNESS = 0.58;
		SPECULAR = 0.36;
		RIM = 0.14;
		RIM_TINT = 0.35;
	} else {
		// Winter parkas, quilted baffles, wool coats, and Minnesota buffalo-plaid flannels!
		float y_rel = world_p.y - base_y_v;
		float is_torso = smoothstep(0.58, 0.72, y_rel) * (1.0 - smoothstep(1.36, 1.46, y_rel));
		float weave = sin(world_p.x * 58.0 + world_p.z * 58.0) * sin(world_p.y * 62.0) * 0.032;

		// Horizontal quilted puffer stitching on ~55% of fans; buffalo plaid flannel on ~28%.
		float style_band = fract(fan_seed * 7.31);
		float detail = weave;
		float rough = 0.84;
		if (style_band < 0.55) {
			float quilt = sin(y_rel * 52.0);
			float seam = smoothstep(0.78, 0.98, abs(quilt));
			detail += (quilt * 0.055 - seam * 0.10) * is_torso;
			rough = mix(0.84, 0.66, is_torso);
		} else if (style_band < 0.84) {
			float px = step(0.0, sin(world_p.x * 26.0 + world_p.z * 26.0));
			float py = step(0.0, sin(y_rel * 28.0));
			float plaid = mix(0.58, 1.04, 0.5 * px + 0.5 * py);
			col = mix(col, col * plaid, is_torso * 0.78);
			rough = 0.90;
		} else {
			// Knit winter sweater / team jersey horizontal chest stripe.
			float stripe = smoothstep(0.055, 0.02, abs(y_rel - 1.06));
			col = mix(col, vec3(0.92, 0.90, 0.84), stripe * is_torso * 0.68);
			detail += sin(y_rel * 110.0) * 0.025 * is_torso;
			rough = 0.88;
		}

		// Soft vertical grounding AO toward snowbank & parka hem.
		float ao = 0.74 + 0.26 * smoothstep(0.05, 1.15, y_rel);
		ALBEDO = clamp(col * (1.0 + detail) * ao, vec3(0.0), vec3(1.0));
		ROUGHNESS = rough;
		SPECULAR = 0.24;
		RIM = 0.18;
		RIM_TINT = 0.48;
	}
}
