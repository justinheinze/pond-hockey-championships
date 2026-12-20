shader_type spatial;
// Baled straw under the twine. Thin stems follow the long axis of each bale.
varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

float hash_cell(vec2 id) {
	vec3 q = fract(id.xyx * vec3(0.1031,0.1030,0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float stalk(vec2 p) {
	vec2 cell = floor(p);
	float fleck = hash_cell(cell);
	vec2 f = fract(p);
	float stem = abs(f.y - 0.5 + (f.x-0.5)*(fleck-0.5)*1.4);
	float aa = min(0.52, fwidth(p.y)*0.42);
	return (1.0-smoothstep(0.09,0.19+aa,stem)) * (fleck-0.44);
}

void fragment() {
	vec3 p = local_pos;
	vec2 uv = abs(local_normal.y) > 0.5 ? p.xz : (abs(local_normal.x) > 0.5 ? p.zy * vec2(5.0,1.0) : p.xy);
	float streak = stalk(uv*vec2(7.0,84.0));
	float tufts = stalk(vec2(uv.x+1.2,uv.y+0.092*uv.x)*vec2(11.0,43.0));
	float fibre = streak + tufts * 0.75;
	float mask = sin(uv.x*32.0+sin(uv.y*45.0))*0.065;
	vec3 straw = mix(vec3(0.15,0.070,0.023),vec3(0.80,0.56,0.21),clamp(0.37+fibre+mask,0.0,1.0));
	float frost = smoothstep(0.225,0.257,p.y+fibre*0.05+sin(p.x*17.0)*0.009);
	ALBEDO = mix(straw * smoothstep(-0.36,0.02,p.y), vec3(0.77,0.85,0.96), frost);
	ROUGHNESS = 0.94;
}
