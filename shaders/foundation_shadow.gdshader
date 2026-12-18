shader_type canvas_item;
render_mode unshaded;

// Distances in ground metres. The projection compresses the vertical axis by half.
instance uniform vec2 half_size = vec2(2.0);
instance uniform float reach = 1.0;
instance uniform float width_m = 10.0;

float footprint(vec2 p, vec2 extent) {
	vec2 d = abs(p) - extent;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

void fragment() {
	vec2 p = (UV - 0.5) * width_m;
	vec2 ground = vec2(p.x + p.y, p.y - p.x) * 0.70710678;
	float near = footprint(ground, half_size);
	vec2 cast = vec2(0.44, -0.90) * reach;
	float far = footprint(ground - cast, half_size * 0.88);
	float contact = 0.49 * (1.0 - smoothstep(-0.08, 0.48, near));
	float shade = 0.32 * (1.0 - smoothstep(-0.23, 0.56, far));
	COLOR = vec4(0.06, 0.071, 0.081, contact + shade * (1.0 - contact));
}
