shader_type canvas_item;
render_mode unshaded;

instance uniform float phase = 0.0;
instance uniform float offset_seed = 0.0;
instance uniform bool broken_edges = false;
varying float opacity;

void vertex() {
	opacity = COLOR.a;
}

float hash_cell(vec2 cell) {
	vec3 q = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Wrap vertically at the end of the animation cycle.
float field(vec2 p, float period) {
	vec2 a = floor(p);
	vec2 b = a + 1.0;
	a.y = mod(a.y, period);
	b.y = mod(b.y, period);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash_cell(a), hash_cell(vec2(b.x, a.y)), f.x),
		mix(hash_cell(vec2(a.x, b.y)), hash_cell(b), f.x), f.y);
}

void fragment() {
	float h = 0.8 - UV.y;
	float x = UV.x - 0.5 - 0.16 * h * h;
	vec2 p = vec2(x + offset_seed, h);
	float roll = field(p * vec2(5.0, 3.0) - vec2(0.0, phase * 18.0), 18.0) - 0.5;
	x += roll * (0.08 + 0.30 * h);
	p.x = x + offset_seed;
	float curl = field(p * vec2(12.0, 6.0) - vec2(0.0, phase * 31.0), 31.0);
	float detail = field(p * vec2(27.0, 15.0) - vec2(0.0, phase * 57.0), 57.0);
	float fuel = 0.63 * curl + 0.32 * detail + 0.24 * roll;
	float body = length(vec2(x * 2.8, (h - 0.06) * (h < 0.06 ? 4.8 : 1.33)));
	float heat = 0.42 + fuel - body - 0.32 * h;
	if (broken_edges) {
		float eddy = field(p * vec2(46.0,20.0) - vec2(0.0, phase * 69.0),69.0);
		float tongues = field(p * vec2(17.0,3.0) - vec2(0.0, phase * 15.0),15.0);
		heat += 0.56*(tongues - 0.45) + 0.43*(eddy - 0.5) + 0.34*(detail - 0.5);
		heat -= 0.42 * smoothstep(0.34,0.48,abs(UV.x - 0.5));
	}
	float alpha = smoothstep(0.025, 0.32, heat) * smoothstep(-0.17, 0.0, h);
	vec3 fire = mix(vec3(0.71, 0.12, 0.024), vec3(1.0, 0.42, 0.045), smoothstep(0.10, 0.53, heat));
	fire = mix(fire, vec3(1.0, 0.91, 0.54), smoothstep(0.53, 0.98, heat));
	if (broken_edges) {
		fire = mix(fire, vec3(1.0,0.99,0.86),smoothstep(0.75,1.1,heat));
		alpha *= smoothstep(0.0,0.11,min(UV.x,1.0-UV.x));
	}
	COLOR = vec4(fire, opacity * alpha * (1.0 - smoothstep(0.65, 0.79, h)));
}
