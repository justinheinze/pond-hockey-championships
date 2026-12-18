shader_type spatial;
render_mode unshaded, depth_draw_never, world_vertex_coords, shadows_disabled;

// A short, soft contact shadow directly below the blade supplements the long
// sun shadow. Follow the skate's yaw but stay flat on the ice as it rolls.
varying float contact;

void vertex() {
	contact = 1.0 - smoothstep(0.0, 0.18, MODEL_MATRIX[3].y);
	VERTEX.y = 0.0;
	VERTEX += normalize(CAMERA_POSITION_WORLD - VERTEX) * 0.015;
}

void fragment() {
	vec2 offset = abs(UV - 0.5);
	offset.y = max(offset.y - 0.16, 0.0) * 1.5;
	ALBEDO = vec3(0.016, 0.037, 0.074);
	ALPHA = contact * 0.42 * (1.0 - smoothstep(0.0, 0.5, length(offset)));
}
