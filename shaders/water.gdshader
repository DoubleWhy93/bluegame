shader_type spatial;

uniform vec3 deep : source_color = vec3(0.04, 0.2, 0.33);
uniform vec3 shallow : source_color = vec3(0.1, 0.4, 0.5);

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float a = wp.x * 1.3 + TIME * 1.4;
	float b = wp.z * 1.7 - TIME * 1.1;
	float w = sin(a) * 0.5 + sin(b) * 0.5;
	ALBEDO = mix(deep, shallow, w * 0.25 + 0.4);
	METALLIC = 0.2;
	ROUGHNESS = 0.08;
	NORMAL_MAP = vec3(0.5 + 0.08 * cos(a), 0.5 + 0.08 * cos(b), 1.0);
}
