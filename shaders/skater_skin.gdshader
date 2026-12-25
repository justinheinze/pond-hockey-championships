shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, sss_mode_skin;
// Lifelike outdoor winter skin: UV-mapped anatomical hemoglobin flush,
// melanin/freckle micro-variation, vermilion lips, lash/brow/nostril cavity,
// per-skater jaw stubble & buzzed scalp, regional T-zone roughness, skin pores
// normal relief, and Forward+ skin-mode subsurface scattering.

uniform vec4 albedo_color : source_color = vec4(0.80, 0.52, 0.38, 1.0);
uniform vec4 hair_color : source_color = vec4(0.16, 0.10, 0.06, 1.0);
uniform sampler2D detail_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D masks_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pbr_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float stubble_amount = 0.24;
uniform float buzz_amount = 0.18;
uniform float winter_flush = 0.88;
uniform float normal_strength = 1.05;

void fragment() {
	vec3 detail = texture(detail_map, UV).rgb;
	vec3 masks = texture(masks_map, UV).rgb;
	vec3 pbr = texture(pbr_map, UV).rgb;

	float flush = detail.r;
	float melanin = detail.g;
	float lips = detail.b;
	float dark_lines = masks.r;
	float cavity = masks.g;
	float stubble = masks.b;
	float rough = pbr.r;
	float sss_mask = pbr.g;
	float scalp_buzz = pbr.b;

	vec3 base = albedo_color.rgb;
	float lum = clamp(dot(base, vec3(0.299, 0.587, 0.114)), 0.05, 0.95);

	// Subtle organic melanin & skin mottling (preserves natural hue across all 6 tones).
	float mel_shift = (melanin - 0.5) * 2.0;
	vec3 col = base * mix(vec3(1.06, 1.03, 1.00), vec3(0.80, 0.72, 0.67), clamp(mel_shift * 0.5 + 0.5, 0.0, 1.0));
	col = mix(base, col, 0.62);

	// Cold outdoor capillary flush (cheeks, nose tip, ears, canthus) scaled by tone luminance.
	vec3 flush_target = base * vec3(1.12, 0.66, 0.60) + vec3(0.10, 0.014, 0.014) * sqrt(lum);
	col = mix(col, flush_target, clamp(flush * winter_flush * 0.48, 0.0, 0.62));

	// Natural vermilion lips (adapts smoothly across all 6 skin tones).
	vec3 lip_tint = mix(base * vec3(0.88, 0.50, 0.49), vec3(0.52, 0.16, 0.17), 0.30 + 0.22 * lum);
	col = mix(col, lip_tint, lips * 0.76);

	// Per-skater 5-o'clock jaw stubble & closely buzzed scalp shadow matched to hair colour.
	vec3 follicle_tint = mix(base * 0.54, hair_color.rgb * 0.78 + vec3(0.02, 0.025, 0.03), 0.46);
	col = mix(col, follicle_tint, clamp(stubble * stubble_amount * 0.46, 0.0, 0.55));
	col = mix(col, follicle_tint, clamp(scalp_buzz * buzz_amount * 0.54, 0.0, 0.62));

	// Crisp anatomical occlusion lines (lash rim, brow root bed, mouth seam, nostrils).
	vec3 line_tint = mix(base * 0.18, hair_color.rgb * 0.30, 0.45);
	col = mix(col, line_tint, clamp(dark_lines * 0.78, 0.0, 0.86));

	// Combine high-res baked cavity AO with subtle vertex AO.
	float ao = mix(1.0, cavity, 0.74) * mix(1.0, COLOR.r, 0.58);
	ALBEDO = col * ao;

	NORMAL_MAP = texture(normal_map, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;

	// Physically based T-zone / lip gloss vs matte cold cheeks and rough stubble.
	ROUGHNESS = clamp(rough + stubble * stubble_amount * 0.09 + scalp_buzz * buzz_amount * 0.08, 0.24, 0.86);
	SPECULAR = 0.48;
	AO = mix(0.65, 1.0, cavity);
	AO_LIGHT_AFFECT = 0.45;

	// Warm living subsurface scatter in ears, nose tip, cheeks and lips. Only
	// Forward+ draws it; asking the lighter renderer for it does nothing but
	// stop one of the shader's variants from compiling.
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	SSS_STRENGTH = sss_mask * 0.62;
	SSS_TRANSMITTANCE_COLOR = vec4(0.88, 0.22, 0.11, 1.0);
	SSS_TRANSMITTANCE_DEPTH = 0.42;
	SSS_TRANSMITTANCE_BOOST = 0.18;
#endif

	// Subtle cold-air peach-fuzz grazing rim.
	RIM = 0.10;
	RIM_TINT = 0.35;
}
