shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
// A diffuse patch of sky occlusion beneath spectators and equipment.
void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world += normalize(CAMERA_POSITION_WORLD - world) * 0.009;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 d = abs(UV * 2.0 - 1.0);
	float fade = 1.0 - smoothstep(0.08, 1.0, length(d));
	ALBEDO = vec3(0.044, 0.086, 0.154);
	ALPHA = 0.42 * fade;
}
