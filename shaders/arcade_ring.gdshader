shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// A flat ring on the ice for arcade specials: a bright band at the rim and a
// faint wash inside it. Drawn on a 2 m plane, so scale is the radius in metres.

uniform vec4 tint : source_color = vec4(1.0);
// Thickness of the band, as a share of the radius.
uniform float width = 0.22;
uniform float fade = 1.0;

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float band = smoothstep(1.0 - width, 1.0 - width * 0.45, r) * (1.0 - smoothstep(0.93, 1.0, r));
	float wash = (1.0 - smoothstep(0.0, 1.0, r)) * 0.16 + smoothstep(0.2, 1.0, r) * (1.0 - step(1.0, r)) * 0.12;
	ALBEDO = tint.rgb;
	ALPHA = clamp(band * 0.9 + wash, 0.0, 1.0) * tint.a * fade;
}
