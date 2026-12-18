shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, world_vertex_coords;
// Soft grounded contact shadow underneath the puck to make saucer & lob height instant to read.

uniform float opacity = 0.45;
uniform float softness = 0.35;

void vertex() {
	VERTEX += normalize(CAMERA_POSITION_WORLD - VERTEX) * 0.025;
}

void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float disc = 1.0 - smoothstep(max(0.05, 0.55 - softness), 0.98, r);
	ALBEDO = vec3(0.02, 0.05, 0.10);
	ALPHA = disc * opacity;
}
