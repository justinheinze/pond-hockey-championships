shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Photographic winter snow: wind-scoured sastrugi micro-normals, vertex-tinted
// blue-packed snowbank cuts, soft icy subsurface scattering, and crisp
// view-dependent cold powder micro-crystal sparkles.

uniform vec4 snow_color : source_color = vec4(0.91, 0.94, 0.985, 1.0);
uniform sampler2D drift_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float drift_scale = 0.12;
uniform float sparkle_strength = 0.52;

varying vec3 world_pos;
varying vec3 world_nrm;

float hash31(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yxz + 19.19);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// World-space triplanar snowdrift + fine wind-ripple normals.
	// Flat horizontal snow slabs have w.y == 1 and skip the X/Z anisotropic fetches.
	vec3 w = pow(abs(normalize(world_nrm)), vec3(4.0));
	w /= max(0.0001, w.x + w.y + w.z);
	vec3 p_macro = world_pos * drift_scale;
	vec3 p_fine = world_pos * (drift_scale * 5.8);

	vec3 pert_macro = vec3(0.0);
	vec3 pert_fine = vec3(0.0);
	if (w.x > 0.01) {
		vec2 n_mx = texture(drift_normal, p_macro.zy).rg * 2.0 - 1.0;
		vec2 n_fx = texture(drift_normal, p_fine.zy + vec2(3.7, 1.9)).rg * 2.0 - 1.0;
		pert_macro += vec3(0.0, n_mx.y, n_mx.x) * w.x;
		pert_fine += vec3(0.0, n_fx.y, n_fx.x) * w.x;
	}
	if (w.y > 0.01) {
		vec2 n_my = texture(drift_normal, p_macro.xz).rg * 2.0 - 1.0;
		vec2 n_fy = texture(drift_normal, p_fine.xz + vec2(3.7, 1.9)).rg * 2.0 - 1.0;
		pert_macro += vec3(n_my.x, 0.0, n_my.y) * w.y;
		pert_fine += vec3(n_fy.x, 0.0, n_fy.y) * w.y;
	}
	if (w.z > 0.01) {
		vec2 n_mz = texture(drift_normal, p_macro.xy).rg * 2.0 - 1.0;
		vec2 n_fz = texture(drift_normal, p_fine.xy + vec2(3.7, 1.9)).rg * 2.0 - 1.0;
		pert_macro += vec3(n_mz.x, n_mz.y, 0.0) * w.z;
		pert_fine += vec3(n_fz.x, n_fz.y, 0.0) * w.z;
	}

	vec3 pert_world = pert_macro * 0.42 + pert_fine * 0.16;
	vec3 pert_view = (VIEW_MATRIX * vec4(pert_world, 0.0)).xyz;
	NORMAL = normalize(NORMAL + pert_view - NORMAL * dot(NORMAL, pert_view));

	// Subtle cold powder crystal micro-glints on sunlit snow within 38m of camera.
	float cam_dist = length(CAMERA_POSITION_WORLD - world_pos);
	float near_mask = 1.0 - smoothstep(14.0, 42.0, cam_dist);
	float sparkle = 0.0;
	if (near_mask > 0.01 && sparkle_strength > 0.01) {
		vec3 view_dir = normalize(CAMERA_POSITION_WORLD - world_pos);
		vec3 cell = floor(world_pos * 26.0);
		vec3 facet = normalize(hash33(cell) * 2.0 - 1.0 + vec3(0.0, 0.85, 0.0));
		float align = max(dot(facet, normalize(view_dir + vec3(0.0, 0.65, 0.0))), 0.0);
		float glint = pow(align, 46.0) * step(0.84, hash31(cell + 17.3));
		sparkle = glint * near_mask * sparkle_strength;
	}

	// Preserve vertex-coloured packed blue snowbank faces (COLOR.rgb).
	vec3 col = snow_color.rgb * COLOR.rgb;
	ALBEDO = col;
	ROUGHNESS = clamp(0.88 - sparkle * 0.68, 0.16, 0.96);
	SPECULAR = 0.42 + sparkle * 0.55;
	EMISSION = vec3(0.88, 0.94, 1.0) * (sparkle * 0.45);
	// Artistic cool-blue snow translucency via inline BACKLIGHT rather than
	// full-screen hardware SSS (which otherwise blurs the entire snowfield).
	BACKLIGHT = vec3(0.14, 0.22, 0.34);
	RIM = 0.14;
	RIM_TINT = 0.38;
}
