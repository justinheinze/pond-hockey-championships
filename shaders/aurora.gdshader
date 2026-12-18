shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// A curtain of northern lights. UV.x runs along the curtain and UV.y from
// its lower hem (0) up to where it fades into the sky (1).

uniform sampler2D rays : repeat_enable, filter_linear;
uniform float brightness = 1.0;
uniform float speed = 0.015;

void vertex() {
	// The whole curtain sways slowly, its top more than its hem.
	VERTEX.x += sin(TIME * 0.11 + VERTEX.z * 0.01) * 16.0 * UV.y;
}

void fragment() {
	float t = TIME * speed;
	float broad = texture(rays, vec2(UV.x * 0.55 - t * 0.6, 0.2)).r;
	float pleats = texture(rays, vec2(UV.x * 3.1 + t, 0.5)).r;
	float fine = texture(rays, vec2(UV.x * 13.0 - t * 2.3, 0.8)).r;
	float curtain = smoothstep(0.3, 0.75, pleats * 0.6 + fine * 0.4) * smoothstep(0.32, 0.6, broad);
	float hem = smoothstep(0.0, 0.05, UV.y);
	float fade = pow(1.0 - UV.y, 1.6 + fine);
	vec3 green = vec3(0.12, 1.0, 0.42);
	vec3 violet = vec3(0.5, 0.16, 0.85);
	vec3 colour = mix(green, violet, smoothstep(0.3, 0.9, UV.y + (fine - 0.5) * 0.3));
	ALBEDO = colour * curtain * hem * fade * brightness;
}
