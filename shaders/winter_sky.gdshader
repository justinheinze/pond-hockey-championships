shader_type sky;
// Atmospheric Minnesota winter sky: Rayleigh/Mie horizon scattering, two-layer
// perspective-foreshortened winter stratus & cirrus clouds with sunward silver
// lining, crisp multi-scale pinpoint stars, subtle Milky Way, urban skyline
// glow, and aurora horizon bounce.

uniform vec3 sky_top : source_color = vec3(0.18, 0.36, 0.62);
uniform vec3 sky_horizon : source_color = vec3(0.98, 0.78, 0.60);
uniform vec3 ground_bottom : source_color = vec3(0.65, 0.72, 0.82);
uniform vec3 ground_horizon : source_color = vec3(0.88, 0.82, 0.78);
uniform float sky_curve = 0.14;
uniform float sky_energy = 1.0;

uniform vec3 cloud_lit : source_color = vec3(1.0, 0.86, 0.70);
uniform vec3 cloud_shadow : source_color = vec3(0.36, 0.44, 0.58);
uniform float cloud_cover = 0.48;
uniform float cirrus_amount = 0.42;
uniform float cloud_speed = 0.012;

uniform float sun_disc_deg = 3.0;
uniform vec3 sun_halo_color : source_color = vec3(1.0, 0.76, 0.48);
uniform float sun_halo_strength = 0.65;

uniform float star_brightness = 0.0;
uniform float milky_way = 0.0;
uniform vec3 city_glow_color : source_color = vec3(1.0, 0.62, 0.30);
uniform float city_glow = 0.0;
uniform float aurora_glow = 0.0;
// The clock for the clouds and the stars. It is set from scenery.gd rather
// than read from TIME: a sky shader that reads TIME has its reflection map
// redrawn every single frame, which costs more than drawing the sky itself.
global uniform float sky_time;
// Changing this is how scenery.gd asks for a fresh reflection map.
uniform float reflection_tick = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float hash31(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 6; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.04 + vec2(17.1, 31.7);
		a *= 0.49;
	}
	return v;
}

float cirrus_fbm(vec2 p) {
	float v = 0.0;
	float a = 0.52;
	vec2 warp = vec2(vnoise(p * 0.7 + vec2(3.1, 7.4)), vnoise(p * 0.7 + vec2(11.3, 2.9)));
	p += (warp - 0.5) * 1.4;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * vec2(2.15, 1.85) + vec2(9.3, 4.7);
		a *= 0.48;
	}
	return v;
}

vec3 star_layer(vec3 dir, float scale, float threshold, float t) {
	vec3 cell = floor(dir * scale);
	vec3 f = fract(dir * scale) - 0.5;
	float rnd = hash31(cell);
	if (rnd < threshold) {
		return vec3(0.0);
	}
	vec3 jitter = vec3(
		hash31(cell + vec3(13.7, 0.0, 0.0)),
		hash31(cell + vec3(0.0, 29.1, 0.0)),
		hash31(cell + vec3(0.0, 0.0, 47.3))
	) - 0.5;
	float d = length(f - jitter * 0.62);
	float core = smoothstep(0.16, 0.0, d);
	float mag = pow((rnd - threshold) / (1.0 - threshold), 2.2);
	float twinkle = 0.76 + 0.24 * sin(t * (1.8 + 4.5 * hash31(cell + 7.1)) + rnd * 62.8);
	// Realistic star colour temperatures: icy blue-white to warm gold.
	float temp = hash31(cell + 91.3);
	vec3 tint = mix(vec3(0.76, 0.87, 1.0), vec3(1.0, 0.90, 0.74), temp);
	return tint * (core * core) * (0.28 + 1.35 * mag) * twinkle;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;
	vec3 sun_dir = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : normalize(vec3(0.4, 0.4, -0.6));
	float sun_dot = max(dot(dir, sun_dir), 0.0);

	// Base Rayleigh + horizon scattering gradient.
	vec3 col;
	if (up >= 0.0) {
		float curve = pow(1.0 - up, 1.0 / max(0.03, sky_curve * 2.2));
		col = mix(sky_top, sky_horizon, clamp(curve, 0.0, 1.0));
		// Subtle warm/luminous band hugging the distant winter horizon.
		float band = exp(-up * 11.0);
		col += sun_halo_color * band * (0.10 + 0.24 * pow(sun_dot, 2.0)) * sun_halo_strength;
	} else {
		float g = clamp(pow(1.0 + up, 2.4), 0.0, 1.0);
		col = mix(ground_bottom, ground_horizon, g);
	}

	// Atmospheric Mie sun/moon scattering halo.
	if (up > -0.05 && sun_halo_strength > 0.001) {
		float broad = pow(sun_dot, 5.0) * 0.28;
		float inner = pow(sun_dot, 42.0) * 0.55;
		col += sun_halo_color * (broad + inner) * sun_halo_strength * smoothstep(-0.04, 0.08, up);
	}

	// Subtle Minneapolis urban skyglow toward the far skyline (Lake of the Isles).
	if (city_glow > 0.001 && up > -0.02) {
		float az = smoothstep(-0.2, 0.75, -dir.z) * smoothstep(-0.5, 0.6, dir.x + 0.3);
		float dome = exp(-max(up, 0.0) * 8.5) * (0.45 + 0.55 * az);
		col += city_glow_color * dome * city_glow;
	}

	// Subtle emerald-teal aurora horizon airglow (Gunflint Lake).
	if (aurora_glow > 0.001 && up > 0.0) {
		float north = smoothstep(-0.1, 0.85, -dir.z);
		float band = exp(-abs(up - 0.12) * 7.0) * north;
		col += vec3(0.08, 0.42, 0.28) * band * aurora_glow;
	}

	// Pinpoint multi-scale stars + subtle Milky Way on night ponds.
	float cloud_alpha = 0.0;
	if (star_brightness > 0.001 && up > 0.01 && !AT_QUARTER_RES_PASS) {
		float horizon_fade = smoothstep(0.02, 0.22, up);
		vec3 stars = star_layer(dir, 145.0, 0.968, sky_time) * 1.15
		           + star_layer(dir, 265.0, 0.980, sky_time) * 0.70;
		if (milky_way > 0.001) {
			float mw_coord = abs(dot(dir, normalize(vec3(0.52, 0.48, 0.70))));
			float mw_band = exp(-mw_coord * mw_coord * 14.0);
			float mw_dust = fbm(dir.xz / (up + 0.35) * 2.4 + vec2(4.2, 1.9));
			col += vec3(0.045, 0.068, 0.11) * mw_band * (0.45 + 0.85 * mw_dust) * milky_way * horizon_fade;
		}
		// Keep stars ready to be attenuated behind clouds below.
		col += stars * star_brightness * horizon_fade;
	}

	// Perspective-foreshortened two-layer winter clouds.
	if (up > 0.004 && (cloud_cover > 0.01 || cirrus_amount > 0.01)) {
		float horizon_mask = smoothstep(0.004, 0.065, up);
		float dome_inv = 1.0 / (up + 0.135);
		vec2 wind_t = vec2(sky_time * cloud_speed, sky_time * cloud_speed * 0.35);

		// Layer 1: High-altitude wispy ice-crystal cirrus streaks.
		if (cirrus_amount > 0.01) {
			vec2 uv_c = dir.xz * dome_inv * 0.72 + wind_t * 0.55;
			uv_c.x *= 0.38;
			float c_n = cirrus_fbm(uv_c);
			float c_mask = smoothstep(0.50 - cirrus_amount * 0.24, 0.76, c_n) * cirrus_amount * horizon_mask;
			vec3 c_col = mix(cloud_shadow, cloud_lit, 0.58 + 0.42 * pow(sun_dot, 1.5));
			col = mix(col, c_col * (1.0 + 0.38 * pow(sun_dot, 3.5)), c_mask * 0.72);
			cloud_alpha = max(cloud_alpha, c_mask * 0.58);
		}

		// Layer 2: Sculpted winter stratus / cumulus deck with wispy warped edges & silver lining.
		if (cloud_cover > 0.01) {
			vec2 uv_s = dir.xz * dome_inv * 0.68 + wind_t;
			vec2 edge_warp = vec2(vnoise(uv_s * 2.2 + vec2(4.1, 1.7)), vnoise(uv_s * 2.2 + vec2(9.3, 6.2))) - 0.5;
			float dens = fbm(uv_s + edge_warp * 0.24);
			float wisp = vnoise(uv_s * 5.2 - wind_t * 0.6 + edge_warp * 0.6);
			float shape = dens * 0.78 + wisp * 0.22;
			float lo = clamp(0.73 - cloud_cover * 0.56, 0.08, 0.68);
			float hi = clamp(lo + 0.22, lo + 0.09, 0.96);
			float cover = smoothstep(lo, hi, shape) * horizon_mask;

			// Sample density slightly toward the sun for directional self-shadowing!
			vec2 sun_step = normalize(sun_dir.xz + vec2(0.0001)) * 0.14;
			float dens_sun = fbm(uv_s + sun_step);
			float lit_edge = clamp((dens - dens_sun) * 3.6 + 0.44, 0.0, 1.0);
			float silver = pow(sun_dot, 4.5) * (1.0 - cover * 0.45) * 1.25;
			float light_k = clamp(lit_edge * 0.78 + (1.0 - cover) * 0.20 + silver, 0.0, 1.35);

			vec3 c_col = mix(cloud_shadow, cloud_lit, clamp(light_k, 0.0, 1.0));
			c_col += sun_halo_color * silver * sun_halo_strength * 0.60;
			c_col = mix(sky_horizon, c_col, smoothstep(0.008, 0.095, up));
			col = mix(col, c_col, cover * 0.92);
			cloud_alpha = max(cloud_alpha, cover * 0.92);
		}
	}

	// Crisp sun or moon disc (softly veiled when behind thick storm clouds).
	if (LIGHT0_ENABLED && sun_disc_deg > 0.1 && up > -0.02) {
		float ang_rad = acos(clamp(dot(dir, sun_dir), -1.0, 1.0));
		float disc_rad = radians(sun_disc_deg * 0.5);
		float disc = 1.0 - smoothstep(disc_rad * 0.65, disc_rad * 1.18, ang_rad);
		float veil = 1.0 - cloud_alpha * 0.82;
		col += LIGHT0_COLOR * (disc * (2.6 + LIGHT0_ENERGY * 1.1) * veil);
	}

	COLOR = col * sky_energy + vec3(reflection_tick * 0.0);
}
