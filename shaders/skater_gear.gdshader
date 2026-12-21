shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Tangent-free triplanar PBR equipment shader for hockey gloves, palms,
// carbon/leather skate boots, TPU holders, brushed runner steel, ash/carbon
// sticks, and woven cloth stick tape.

uniform vec4 albedo_color : source_color = vec4(0.30, 0.17, 0.07, 1.0);
uniform sampler2D gear_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gear_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float tex_scale = 7.0;
uniform float tex_amount = 0.85;
uniform float normal_strength = 0.45;
uniform float roughness_val = 0.52;
uniform float metallic_val = 0.0;
uniform float clearcoat_val = 0.0;
uniform float scuff_amount = 0.25;

varying vec3 obj_p;
varying vec3 obj_n;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash3(i + vec3(0, 0, 0)), hash3(i + vec3(1, 0, 0)), f.x),
		    mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
		    mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y),
		f.z
	);
}

void vertex() {
	obj_p = VERTEX;
	obj_n = NORMAL;
}

void fragment() {
	vec3 n_obj = normalize(obj_n);
	vec3 w = pow(abs(n_obj), vec3(4.0));
	w /= max(0.0001, w.x + w.y + w.z);
	vec3 p = obj_p * tex_scale;

	vec3 grain_raw = vec3(0.0);
	vec3 pert_local = vec3(0.0);
	bool do_nrm = normal_strength > 0.01;
	if (w.x > 0.01) {
		grain_raw += texture(gear_tex, p.zy).rgb * w.x;
		if (do_nrm) {
			vec2 nx = texture(gear_normal, p.zy).rg * 2.0 - 1.0;
			pert_local += vec3(0.0, nx.y, nx.x) * w.x;
		}
	}
	if (w.y > 0.01) {
		grain_raw += texture(gear_tex, p.xz).rgb * w.y;
		if (do_nrm) {
			vec2 ny = texture(gear_normal, p.xz).rg * 2.0 - 1.0;
			pert_local += vec3(ny.x, 0.0, ny.y) * w.y;
		}
	}
	if (w.z > 0.01) {
		grain_raw += texture(gear_tex, p.xy).rgb * w.z;
		if (do_nrm) {
			vec2 nz = texture(gear_normal, p.xy).rg * 2.0 - 1.0;
			pert_local += vec3(nz.x, nz.y, 0.0) * w.z;
		}
	}
	vec3 grain = mix(vec3(1.0), grain_raw, tex_amount);
	if (do_nrm) {
		vec3 pert_world = (MODEL_MATRIX * vec4(pert_local * normal_strength, 0.0)).xyz;
		vec3 pert_view = (VIEW_MATRIX * vec4(pert_world, 0.0)).xyz;
		NORMAL = normalize(NORMAL + pert_view - NORMAL * dot(NORMAL, pert_view));
	}

	// Subtle rink-wear micro-scuffs on sticks, holders, boots & gloves.
	float scuff = (vnoise(obj_p * 26.0) * 0.65 + vnoise(obj_p * 74.0) * 0.35 - 0.5) * scuff_amount;
	float baked_ao = COLOR.r;
	vec3 col = albedo_color.rgb * grain * baked_ao * (1.0 + scuff * 0.14);

	ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
	METALLIC = metallic_val;
	ROUGHNESS = clamp(roughness_val + scuff * 0.24 - (grain.r - 0.90) * 0.22, 0.08, 0.96);
	SPECULAR = mix(0.46, 0.68, clearcoat_val);
	if (clearcoat_val > 0.01) {
		CLEARCOAT = clearcoat_val;
		CLEARCOAT_ROUGHNESS = clamp(0.14 + abs(scuff) * 0.25, 0.06, 0.45);
	}
	RIM = 0.08 * (1.0 - metallic_val);
	RIM_TINT = 0.45;
}
