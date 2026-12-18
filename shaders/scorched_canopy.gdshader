shader_type canvas_item;

instance uniform float burn : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 leaf = COLOR.rgb;
	float green = smoothstep(0.005, 0.064, leaf.g - max(leaf.r, leaf.b));
	float light = dot(leaf, vec3(0.25, 0.65, 0.1));
	vec3 ash = vec3(0.03, 0.027, 0.024) + vec3(0.56, 0.50, 0.42) * light;
	COLOR.rgb = mix(leaf, ash, burn * (0.18 + 0.74 * green));
}
