shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Dynamic pro-hockey clothing shader: jerseys, sleeves, breezers, knit socks,
// under-jersey hoodies, knit toques/poms, beanies and trapper ear flaps.
// Combines real-time spring-damped inertial drag, turn flare, braking surge,
// rotational shot follow-through, wind flutter waves, dynamic wrinkle shading,
// and tangent-free triplanar pro air-knit weave texture.

uniform vec4 albedo_color : source_color = vec4(0.60, 0.05, 0.07, 1.0);
uniform sampler2D weave_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D weave_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float weave_scale = 3.6;
uniform float weave_amount = 1.0;
uniform float normal_strength = 0.48;
uniform float fabric_roughness = 0.80;
uniform float sheen = 0.16;
uniform float cloth_scale = 1.0;

// Physics-driven per-skater cloth state (world space).
uniform vec3 cloth_lag = vec3(0.0);
uniform vec3 flow_dir = vec3(0.0, 0.0, -1.0);
uniform vec3 skater_root = vec3(0.0);
uniform float airflow = 0.0;
uniform float flutter_phase = 0.0;
uniform float twist_lag = 0.0;

varying vec3 tex_pos;
varying vec3 tex_nrm;
varying float ripple_val;

void vertex() {
	tex_pos = VERTEX;
	tex_nrm = NORMAL;
	float pin = COLOR.a * cloth_scale;
	ripple_val = 0.0;

	if (pin > 0.004) {
		vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
		// The cloth is pushed along the direction the rig keeps in TANGENT: the
		// same one for every vertex at a place. Along a crease the normals of
		// those vertices differ, and pushing each along its own tore the cloth.
		vec3 push_nrm = normalize((MODEL_MATRIX * vec4(TANGENT, 0.0)).xyz);

		// Aerodynamic traveling waves moving downstream along relative airflow.
		float speed_k = clamp(airflow / 10.0, 0.14, 1.0);
		float phase1 = dot(world_pos, flow_dir) * 11.5 - flutter_phase + world_pos.y * 9.0;
		float phase2 = dot(world_pos, flow_dir) * 21.0 - flutter_phase * 1.73 - world_pos.y * 14.0;
		float w1 = sin(phase1);
		float w2 = sin(phase2) * 0.42;
		float ripple = w1 + w2;
		ripple_val = ripple * speed_k * pin;

		// Rotational angular inertia around skater vertical axis during shots, dekes & spins.
		vec3 rel = world_pos - skater_root;
		vec3 tangent = vec3(-rel.z, 0.0, rel.x);
		vec3 rot_disp = tangent * (twist_lag * 0.22);

		// Lateral flutter perpendicular to airflow + outward surface breath.
		vec3 across = normalize(cross(flow_dir, vec3(0.0, 1.0, 0.0)) + vec3(0.001, 0.0, 0.0));
		vec3 wave_disp = (push_nrm * (0.68 * ripple) + across * (0.45 * w1)) * (0.015 * speed_k);

		// Combine inertial lag (drag + turn flare + stop surge + stride bounce),
		// rotational follow-through, and aerodynamic wave flutter.
		float p2 = pin * (0.45 + 0.55 * pin);
		vec3 world_disp = (cloth_lag + rot_disp + wave_disp) * p2;

		// Prevent loose hems & sleeves from clipping inward into pads/breezers.
		float move_mag = length(cloth_lag) + abs(twist_lag) * 0.045 + 0.010 * speed_k;
		float inward = dot(world_disp, push_nrm);
		if (inward < 0.0) {
			world_disp -= push_nrm * (inward * 0.74);
		}
		world_disp += push_nrm * (min(move_mag, 0.095) * 0.26 * pin);

		mat3 inv_m = inverse(mat3(MODEL_MATRIX));
		VERTEX += inv_m * world_disp;
		vec3 n_tilt = world_nrm + flow_dir * (cos(phase1) * 0.16 * speed_k * pin);
		NORMAL = normalize(inv_m * normalize(n_tilt));
	}
}

void fragment() {
	vec3 n_obj = normalize(tex_nrm);
	vec3 w = pow(abs(n_obj), vec3(3.5));
	w /= max(0.0001, w.x + w.y + w.z);
	vec3 p = tex_pos * weave_scale;

	float weave_raw = 0.0;
	vec3 pert_local = vec3(0.0);
	bool do_nrm = normal_strength > 0.01;
	if (w.x > 0.01) {
		weave_raw += texture(weave_tex, p.zy).r * w.x;
		if (do_nrm) {
			vec2 nx = texture(weave_normal, p.zy).rg * 2.0 - 1.0;
			pert_local += vec3(0.0, nx.y, nx.x) * w.x;
		}
	}
	if (w.y > 0.01) {
		weave_raw += texture(weave_tex, p.xz).r * w.y;
		if (do_nrm) {
			vec2 ny = texture(weave_normal, p.xz).rg * 2.0 - 1.0;
			pert_local += vec3(ny.x, 0.0, ny.y) * w.y;
		}
	}
	if (w.z > 0.01) {
		weave_raw += texture(weave_tex, p.xy).r * w.z;
		if (do_nrm) {
			vec2 nz = texture(weave_normal, p.xy).rg * 2.0 - 1.0;
			pert_local += vec3(nz.x, nz.y, 0.0) * w.z;
		}
	}
	float weave = mix(1.0, weave_raw, weave_amount);
	if (do_nrm) {
		vec3 pert_world = (MODEL_MATRIX * vec4(pert_local * normal_strength, 0.0)).xyz;
		vec3 pert_view = (VIEW_MATRIX * vec4(pert_world, 0.0)).xyz;
		NORMAL = normalize(NORMAL + pert_view - NORMAL * dot(NORMAL, pert_view));
	}

	float fold_shade = 1.0 + clamp(ripple_val * 0.085, -0.11, 0.11);
	float baked_ao = COLOR.r;
	vec3 col = albedo_color.rgb * weave * baked_ao * fold_shade;

	ALBEDO = col;
	ROUGHNESS = clamp(fabric_roughness - clamp(ripple_val * 0.05, -0.04, 0.06), 0.22, 0.96);
	SPECULAR = mix(0.36, 0.56, 1.0 - cloth_scale);
	RIM = sheen;
	RIM_TINT = 0.55;
}
