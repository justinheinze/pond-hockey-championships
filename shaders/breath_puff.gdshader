shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;
// Soft frosty winter breath puff billboarded toward the camera.

instance uniform float puff_alpha = 0.0;

void vertex() {
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0] * s.x,
		INV_VIEW_MATRIX[1] * s.y,
		INV_VIEW_MATRIX[2] * s.z,
		MODEL_MATRIX[3]);
}

void fragment() {
	vec2 d = (UV - vec2(0.5)) * 2.0;
	float r = length(d);
	float wisp = smoothstep(1.0, 0.12, r);
	wisp = wisp * wisp;
	ALBEDO = vec3(0.92, 0.96, 1.0);
	ALPHA = wisp * puff_alpha;
}
