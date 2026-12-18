shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, shadows_disabled;
// A distant city at night. Each building is a flat front whose UV is in
// metres, so every window is the same size whatever the building's shape.
// COLOR.r seeds which windows are lit, COLOR.g is how many, COLOR.b marks a mast.

uniform vec3 wall : source_color = vec3(0.035, 0.045, 0.085);
uniform vec3 warm : source_color = vec3(1.0, 0.74, 0.38);
uniform vec3 cool : source_color = vec3(0.62, 0.82, 1.0);
uniform vec2 window = vec2(4.2, 4.6);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 cell = floor(UV / window);
	vec2 inside = fract(UV / window);
	float seed = COLOR.r * 91.0;
	float lit = step(1.0 - 0.42 * COLOR.g, hash(cell + seed));
	float pane = step(0.2, inside.x) * step(inside.x, 0.8) * step(0.24, inside.y) * step(inside.y, 0.8);
	vec3 lamp = mix(warm, cool, step(0.78, hash(cell * 1.7 + seed)));
	float power = 0.7 + 1.6 * hash(cell + seed + 3.1);
	// Buildings fade toward the ground, into the haze over the city.
	float haze = smoothstep(0.0, 34.0, UV.y);
	vec3 base = mix(vec3(0.1, 0.09, 0.13), wall, haze);
	ALBEDO = mix(base, lamp * power, lit * pane * (0.35 + 0.65 * haze) * (1.0 - COLOR.b));
}
