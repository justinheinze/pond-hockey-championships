shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// GPU vertex-animated pond hockey spectators: subtle cold-weather idle sway
// and mitten waves, erupting into out-of-phase goal jumps when `cheer > 0`.

uniform float cheer = 0.0;

void vertex() {
	vec3 world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = INSTANCE_CUSTOM.r;
	float base_y = INSTANCE_CUSTOM.g;
	float is_arm = INSTANCE_CUSTOM.b;
	float seed = INSTANCE_CUSTOM.a;

	float h = clamp(world_p.y - base_y, 0.0, 2.2);
	float sway = sin(TIME * (1.45 + seed * 0.90) + phase) * 0.036 * h;
	float chill_bob = max(0.0, sin(TIME * (2.55 + seed * 1.15) + phase * 1.7)) * 0.018 * smoothstep(0.18, 0.55, h);
	float wave_x = is_arm * sin(TIME * (4.20 + seed * 1.80) + phase) * 0.055;
	float hop = abs(sin(TIME * (7.60 + seed * 2.60) + phase * 2.3)) * 0.28 * cheer;
	float arm_lift = is_arm * (0.14 + 0.06 * sin(TIME * 11.0 + phase)) * cheer;

	vec3 disp = vec3(sway + wave_x, chill_bob + hop + arm_lift, sway * 0.35);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * disp;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.90;
	SPECULAR = 0.15;
}
