shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, world_vertex_coords;
// Diegetic ice-surface ring shared by the puck halo, player control ring
// (stamina, pass load, shot charge, aim chevron), WYSIWYG pass-target brackets,
// and buried-puck snow beacon.

uniform vec4 ring_color : source_color = vec4(1.0, 0.95, 0.75, 0.55);

// Optional radial arc on the player ring (-1 = hidden).
uniform float meter = -1.0;
// 0 = stamina/default, 1 = pass load, 2 = shot charge, 3 = pass-target brackets, 4 = buried beacon
uniform int mode = 0;
uniform bool loading = false;
uniform bool tired = false;
uniform float pulse = 0.0;
uniform float aim_show = 0.0;
uniform float aim_angle = 0.0;
uniform float phase = 0.0;

void vertex() {
	// Lift slightly toward the camera so it never z-fights with the ice.
	VERTEX += normalize(CAMERA_POSITION_WORLD - VERTEX) * 0.05;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float ang = atan(p.x, p.y); // 0 along local +Z (skater forward)

	if (mode == 3) {
		// WYSIWYG pass-target floor brackets (4 crisp arcs) + gold one-timer pulse.
		float spin = phase * (pulse > 0.15 ? 2.4 : 0.7);
		float seg = smoothstep(0.28, 0.44, abs(sin((ang + spin) * 2.0)));
		float band = smoothstep(0.50, 0.56, r) * (1.0 - smoothstep(0.68, 0.74, r));
		float inner_pulse = pulse * smoothstep(0.36, 0.42, r) * (1.0 - smoothstep(0.45, 0.51, r));
		vec3 col = mix(ring_color.rgb, vec3(1.0, 0.88, 0.28), pulse * 0.88);
		float a = band * seg * mix(ring_color.a, 0.94, pulse) + inner_pulse * 0.55;
		ALBEDO = col;
		ALPHA = clamp(a, 0.0, 1.0);
	} else if (mode == 4) {
		// Pulsing snowbank beacon where the puck buried (high-contrast amber/navy against white snow).
		float wave = fract(phase * 0.85);
		float r_wave = mix(0.26, 0.92, wave);
		float ripple = smoothstep(r_wave - 0.10, r_wave - 0.02, r) * (1.0 - smoothstep(r_wave + 0.02, r_wave + 0.10, r)) * (1.0 - wave);
		float core = smoothstep(0.28, 0.36, r) * (1.0 - smoothstep(0.48, 0.56, r));
		float dark_rim = smoothstep(0.22, 0.28, r) * (1.0 - smoothstep(0.56, 0.62, r));
		vec3 glow = mix(vec3(1.0, 0.72, 0.14), vec3(1.0, 0.90, 0.38), pulse);
		ALBEDO = mix(vec3(0.06, 0.14, 0.24), glow, clamp(core + ripple, 0.0, 1.0));
		ALPHA = clamp(dark_rim * 0.55 + core * 0.95 + ripple * 0.85, 0.0, 1.0);
	} else {
		// Base floor ring (crisper rim so outer meter & aim chevron breathe cleanly).
		float inner_in = (meter >= 0.0 || aim_show > 0.01) ? 0.574 : 0.56;
		float outer_out = (meter >= 0.0 || aim_show > 0.01) ? 0.69 : 0.92;
		float mid_in = inner_in + 0.032;
		float mid_out = outer_out - 0.032;
		float ring = smoothstep(inner_in, mid_in, r) * (1.0 - smoothstep(mid_out, outer_out, r));
		vec3 col = mix(ring_color.rgb, vec3(1.0, 0.90, 0.34), pulse * 0.65);
		float alpha = ring * min(1.0, ring_color.a + pulse * 0.18);

		// Incoming one-timer pulse halo just outside base ring.
		if (pulse > 0.05 && mode == 0) {
			float halo = smoothstep(0.69, 0.74, r) * (1.0 - smoothstep(0.82, 0.90, r));
			col = mix(col, vec3(1.0, 0.88, 0.28), halo * pulse);
			alpha = max(alpha, halo * pulse * 0.78);
		}

		// Radial outer meter arc: stamina (0), pass load (1), or shot charge (2).
		int active_mode = loading ? 1 : mode;
		bool show_arc = meter >= 0.0 && (active_mode > 0 || meter < 0.985 || tired);
		if (show_arc) {
			// 0 at top of screen / ahead, sweeps clockwise 0..1.
			float turn = atan(UV.x - 0.5, 0.5 - UV.y) / TAU + 0.5;
			float arc_in = active_mode == 2 ? 0.68 : 0.708;
			float arc_out = active_mode == 2 ? 0.80 : 0.77;
			float arc = smoothstep(arc_in, arc_in + 0.032, r) * (1.0 - smoothstep(arc_out - 0.032, arc_out, r));
			vec3 fill = vec3(0.95, 0.98, 1.0);
			if (active_mode == 1) {
				fill = mix(vec3(1.0, 0.76, 0.16), vec3(1.0, 0.52, 0.05), clamp(meter, 0.0, 1.0));
			} else if (active_mode == 2) {
				vec3 wrist = vec3(0.42, 0.92, 1.0);
				vec3 snap = vec3(1.0, 0.86, 0.24);
				vec3 slap = vec3(1.0, 0.44, 0.08);
				fill = meter < 0.55 ? mix(wrist, snap, meter / 0.55) : mix(snap, slap, (meter - 0.55) / 0.45);
				fill = mix(fill, vec3(1.0, 0.97, 0.82), pulse * 0.45);
			} else {
				fill = tired ? vec3(1.0, 0.22, 0.08) : (meter < 0.35 ? vec3(1.0, 0.76, 0.24) : vec3(0.94, 0.98, 1.0));
			}
			bool filled = turn < meter;
			vec3 trough = vec3(0.03, 0.08, 0.14);
			col = mix(col, filled ? fill : trough, arc);
			alpha = max(alpha, arc * (filled ? 0.96 : 0.52));
		}

		// Sleek directional aim chevron seated outside the outer meter arc.
		if (aim_show > 0.01) {
			vec2 aim_v = vec2(sin(aim_angle), cos(aim_angle));
			float fwd = dot(p, aim_v);
			float side = abs(dot(p, vec2(-aim_v.y, aim_v.x)));
			float chev_base = show_arc ? 0.84 : 0.72;
			float chev_tip = show_arc ? 1.00 : 0.95;
			float chev_t = clamp((chev_tip - fwd) / max(0.05, chev_tip - chev_base), 0.0, 1.0);
			float chev = smoothstep(chev_base, chev_base + 0.028, fwd) * (1.0 - smoothstep(chev_tip - 0.025, chev_tip, fwd))
				* (1.0 - smoothstep(chev_t * 0.20, chev_t * 0.20 + 0.032, side));
			vec3 chev_col = active_mode == 2 ? vec3(1.0, 0.88, 0.30) : (active_mode == 1 ? vec3(1.0, 0.72, 0.16) : col);
			col = mix(col, chev_col, chev);
			alpha = max(alpha, chev * aim_show);
		}

		ALBEDO = col;
		ALPHA = clamp(alpha, 0.0, 1.0);
	}
}
