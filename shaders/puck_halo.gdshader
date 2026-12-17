shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, world_vertex_coords;
// Soft ring painted on the ice under the puck.

uniform vec4 ring_color : source_color = vec4(1.0, 0.95, 0.75, 0.55);

// Optional stamina / pass power arc on the player ring only.
uniform float meter = -1.0;
uniform bool loading = false;
uniform bool tired = false;

void vertex() {
	// Lift toward the camera so it never z-fights with the ice.
	VERTEX += normalize(CAMERA_POSITION_WORLD - VERTEX) * 0.05;
}

void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float ring = smoothstep(0.45, 0.62, r) * (1.0 - smoothstep(0.72, 0.95, r));
	ALBEDO = ring_color.rgb;
	ALPHA = ring * ring_color.a;
	if (meter >= 0.0 && (meter < 0.99 || loading)) {
		float turn = atan(UV.x - 0.5, 0.5 - UV.y) / TAU + 0.5;
		float arc = smoothstep(0.83, 0.88, r) * (1.0 - smoothstep(0.95, 1.0, r));
		vec3 fill = loading ? vec3(1.0, 0.64, 0.06) : (tired ? vec3(1.0, 0.18, 0.05) : vec3(1.0));
		ALBEDO = mix(ALBEDO, turn < meter ? fill : vec3(0.02, 0.08, 0.12), arc);
		ALPHA = max(ALPHA, arc * 0.95);
	}
}
