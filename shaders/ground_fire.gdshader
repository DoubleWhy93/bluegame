shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

instance uniform float age = 0.0;
instance uniform float seed_offset = 0.0;

float hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash(i), hash(i + vec2(1,0)), f.x),
		mix(hash(i + vec2(0,1)), hash(i + vec2(1,1)), f.x), f.y);
}

void fragment() {
	// Coordinates in projected radii. The top of the quad is reserved for sparks.
	vec2 p = (vec2(UV.x, 1.0 - UV.y) - vec2(0.5, 0.25)) * 2.4;
	vec2 soil = vec2(p.x, p.y * 2.0);
	float t = age * 4.0;
	float spread = 0.58 + 0.42 * smoothstep(0.0, 0.085, age);
	float heat = smoothstep(0.0, 0.035, age) * (1.0 - smoothstep(0.68, 1.0, age));
	float ash = noise2(soil * 5.0 + seed_offset);
	float grit = noise2(soil * 32.0 + seed_offset);
	float edge = length(soil) + (ash - 0.5) * 0.29 + (grit - 0.5) * 0.17;
	float bed = 1.0 - smoothstep(spread - 0.26, spread, edge);
	float coals = smoothstep(0.48, 0.92, grit * 0.64 + ash * 0.36 + 0.09 * sin(t * 7.0 + ash * 15.0));
	vec3 dark = mix(vec3(0.095,0.049,0.026), vec3(1.0,0.23,0.018), coals);
	float coverage = bed * (0.18 + 0.54 * coals);

	// Stagger the roots along the front and back of the patch.
	float flame = 0.0;
	for (int i = 0; i < 3; i++) {
		float row = float(i) - 1.0;
		float x = p.x + seed_offset + row * 7.3;
		float h = p.y - row * 0.28 * sqrt(max(0.0, 1.0 - p.x*p.x)) - 0.13 * (noise2(vec2(x * 6.0, 4.0)) - 0.5);
		float roll = noise2(vec2(x * 5.0, h * 4.0 - t * 4.0));
		float u = x - h * (0.18 + 0.39 * (roll - 0.5));
		float curl = noise2(vec2(u * 16.0, h * 5.0 - t * 7.0));
		float fleck = noise2(vec2(u * 39.0, h * 15.0 - t * 11.0));
		float fuel = noise2(vec2(x * 7.0, t * 1.45));
		float body = 0.52 * roll + 0.59 * curl + 0.36 * fleck + 0.65 * fuel - 0.85;
		body -= smoothstep(spread - 0.31, spread + 0.05, abs(p.x) + 0.11 * abs(row));
		body -= max(h, 0.0) * (1.18 + 0.33 * row) + max(-h, 0.0) * 6.0;
		flame = max(flame, body - (1.0 - heat) * 0.46);
	}
	vec3 fire = mix(vec3(0.81,0.12,0.012), vec3(1.0,0.49,0.045), smoothstep(0.03,0.38,flame));
	fire = mix(fire, vec3(1.0,0.97,0.68), smoothstep(0.35,0.78,flame));
	float lit = smoothstep(0.0,0.34,flame) * sqrt(heat);
	vec2 sparks = vec2(p.x - p.y * 0.24 - 0.035 * sin(t * 8.0 + p.y * 6.0), p.y - t * 0.94);
	vec2 cell = sparks * vec2(33.0, 14.0) + seed_offset;
	float ember = smoothstep(0.969,1.0,hash(floor(cell))) * (1.0 - smoothstep(0.12,0.48,length(fract(cell)-0.5)));
	ember *= heat * smoothstep(0.0,0.35,p.y) * (1.0 - smoothstep(0.38,1.65,length(p)));
	vec4 color = mix(vec4(dark * coverage, coverage), vec4(fire, 0.87), lit);
	color = mix(color, vec4(1.0,0.67,0.16,0.80), ember);
	float fade = smoothstep(0.0,0.05,min(UV.x,1.0-UV.x)) * (1.0 - smoothstep(0.93,1.0,age));
	COLOR = color * fade;
}
