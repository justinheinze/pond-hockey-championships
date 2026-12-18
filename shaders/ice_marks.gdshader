shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, world_vertex_coords;
// Skate cuts and scrapes. One quad per mark; the instance colour's alpha is its strength.

void vertex() {
	VERTEX += normalize(CAMERA_POSITION_WORLD - VERTEX) * 0.04;
}

void fragment() {
	// Keep the centre of the groove crisp and feather its snowy edges.
	float across = 1.0 - smoothstep(0.06, 0.5, abs(UV.x - 0.5));
	ALBEDO = vec3(0.9, 0.95, 1.0);
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	ALPHA = COLOR.a * across * 0.8;
}
