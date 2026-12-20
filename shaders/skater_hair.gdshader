shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Layered hair, eyebrows, beard, mustache, and flowing pond-hockey hair.
// Uses tangent-free triplanar strand texture + normal perturbation so UV-less
// hair meshes get crisp fiber highlights, plus physics-driven streaming &
// flutter on hair_flow (controlled by COLOR.a pin weight: 0 on fixed hair, >0 on flow).

uniform vec4 albedo_color : source_color = vec4(0.16, 0.10, 0.06, 1.0);
uniform sampler2D strand_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D strand_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 flow_lag = vec3(0.0);
uniform vec3 flow_dir = vec3(0.0, 0.0, -1.0);
uniform float airflow = 0.0;
uniform float flutter_phase = 0.0;

varying vec3 obj_pos;
varying vec3 obj_nrm;

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = NORMAL;

	float pin = COLOR.a;
	if (pin > 0.005) {
		vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
		float speed_k = clamp(airflow / 9.5, 0.14, 1.0);
		float wave_t = dot(world_pos, flow_dir) * 14.0 - flutter_phase * 1.45 + world_pos.y * 12.0;
		float wave1 = sin(wave_t);
		float wave2 = sin(wave_t * 1.9 + world_pos.x * 16.0) * 0.45;
		vec3 cross_dir = normalize(cross(flow_dir, vec3(0.0, 1.0, 0.0)) + vec3(0.001, 0.0, 0.0));
		vec3 flutter = (cross_dir * (wave1 + wave2) + vec3(0.0, 0.35 * wave1, 0.0)) * (0.016 * speed_k);
		vec3 world_disp = (flow_lag * 1.25 + flutter) * (pin * pin);
		world_disp += world_nrm * (length(flow_lag) * 0.22 * pin);
		VERTEX += (inverse(MODEL_MATRIX) * vec4(world_disp, 0.0)).xyz;
	}
}

void fragment() {
	vec3 n_obj = normalize(obj_nrm);
	vec3 w = pow(abs(n_obj), vec3(3.0));
	w /= max(0.0001, w.x + w.y + w.z);
	vec3 p = obj_pos * 10.5;

	vec3 sx = texture(strand_tex, vec2(p.z, p.y)).rgb;
	vec3 sy = texture(strand_tex, vec2(p.x, p.z)).rgb;
	vec3 sz = texture(strand_tex, vec2(p.x, p.y)).rgb;
	vec3 strand = sx * w.x + sy * w.y + sz * w.z;

	vec2 nx = (texture(strand_normal, vec2(p.z, p.y)).rg * 2.0 - 1.0);
	vec2 ny = (texture(strand_normal, vec2(p.x, p.z)).rg * 2.0 - 1.0);
	vec2 nz = (texture(strand_normal, vec2(p.x, p.y)).rg * 2.0 - 1.0);
	vec3 pert_local = (vec3(0.0, nx.y, nx.x) * w.x + vec3(ny.x, 0.0, ny.y) * w.y + vec3(nz.x, nz.y, 0.0) * w.z) * 0.65;
	vec3 pert_world = (MODEL_MATRIX * vec4(pert_local, 0.0)).xyz;
	vec3 pert_view = (VIEW_MATRIX * vec4(pert_world, 0.0)).xyz;
	NORMAL = normalize(NORMAL + pert_view - NORMAL * dot(NORMAL, pert_view));

	vec3 col = albedo_color.rgb * mix(vec3(1.0), strand * 1.04, 0.72) * mix(0.32, 1.0, COLOR.r);
	ALBEDO = col;
	ROUGHNESS = clamp(0.48 + (1.0 - strand.r) * 0.24, 0.36, 0.78);
	SPECULAR = 0.42;
	RIM = 0.22;
	RIM_TINT = 0.62;
}
