shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Lifelike wet hockey-player eye: handles both sclera (warm ivory, corner
// vasculature, upper-eyelid shadow) and iris (dark limbal ring, radial stroma
// fibers, golden collarette, lower caustic bounce, glossy cornea clearcoat).

uniform vec4 albedo_color : source_color = vec4(0.31, 0.22, 0.15, 1.0);
uniform bool is_iris = false;

void fragment() {
	vec2 centered = (UV - vec2(0.5)) * 2.0;
	float r = length(centered);
	float ang = atan(centered.y, centered.x);

	// Soft cast shadow from the upper eyelid & subtle lower-lid occlusion.
	float upper_lid_shadow = 1.0 - (is_iris ? 0.42 : 0.52) * smoothstep(0.50, 0.86, UV.y);
	float lower_lid_shadow = 1.0 - 0.14 * (1.0 - smoothstep(0.08, 0.30, UV.y));
	float lid_ao = upper_lid_shadow * lower_lid_shadow;

	if (is_iris) {
		// Multi-frequency radial stroma fibers.
		float f1 = sin(ang * 23.0 + sin(ang * 7.0) * 1.4);
		float f2 = sin(ang * 51.0 - cos(ang * 11.0) * 1.8);
		float f3 = sin(ang * 89.0 + r * 14.0);
		float fibers = 0.5 + 0.25 * f1 + 0.15 * f2 + 0.10 * f3;

		vec3 base = albedo_color.rgb;
		// Slightly richer saturation inside the iris bowl, lighter opposite the overhead sky.
		float caustic = smoothstep(0.64, 0.16, UV.y) * (1.0 - smoothstep(0.68, 0.96, r));
		vec3 iris_col = base * (0.85 + 0.64 * fibers + 0.46 * caustic);

		// Subtle warm amber/ochre collarette ring surrounding the pupil.
		float collarette = exp(-pow((r - 0.44) / 0.11, 2.0));
		iris_col = mix(iris_col, mix(base * 1.35, vec3(0.62, 0.42, 0.16), 0.38), collarette * 0.42);

		// Crisp dark outer limbal ring framing the iris against the white sclera.
		float limbus = smoothstep(0.72, 0.97, r);
		iris_col = mix(iris_col, base * 0.16, limbus * 0.88);

		// Soft inner border into the pupil.
		float pupil_edge = 1.0 - smoothstep(0.32, 0.42, r);
		iris_col = mix(iris_col, vec3(0.015, 0.015, 0.018), pupil_edge * 0.92);

		ALBEDO = iris_col * lid_ao;
		ROUGHNESS = 0.05;
		SPECULAR = 0.85;
		CLEARCOAT = 1.0;
		CLEARCOAT_ROUGHNESS = 0.025;
	} else {
		// Warm natural sclera with subtle reddish-pink corner warmth.
		vec3 sclera = vec3(0.86, 0.83, 0.80);
		float edge_pink = smoothstep(0.38, 0.92, r);
		sclera = mix(sclera, vec3(0.76, 0.55, 0.52), edge_pink * 0.36);
		// Slight darkening around the recessed socket edges.
		float socket_ao = 1.0 - 0.22 * smoothstep(0.62, 1.0, r);
		ALBEDO = sclera * lid_ao * socket_ao;
		ROUGHNESS = 0.07;
		SPECULAR = 0.78;
		CLEARCOAT = 1.0;
		CLEARCOAT_ROUGHNESS = 0.03;
	}
}
