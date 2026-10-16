shader_type spatial;

uniform vec3 base_color : source_color = vec3(0.24, 0.28, 0.21);
uniform vec3 alt_color : source_color = vec3(0.30, 0.32, 0.23);
uniform float tile = 2.0;
uniform float line_width = 0.025;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 c = wp.xz / tile;
	vec2 g = abs(fract(c) - 0.5);
	float line = step(0.5 - line_width, max(g.x, g.y));
	float n = hash(floor(c)) * 0.6 + hash(floor(c * 4.0)) * 0.25;
	vec3 col = mix(base_color, alt_color, n);
	col = mix(col, col * 0.78, line);
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
