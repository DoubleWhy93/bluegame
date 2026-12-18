shader_type canvas_item;
render_mode unshaded, blend_add;

varying float intensity;

void vertex() {
	intensity = COLOR.a;
}

void fragment() {
	vec2 p = UV - vec2(0.172, 0.5);
	vec2 q = p - vec2(0.22, 0.0);
	float cloud = texture(TEXTURE, UV - vec2(0.11 * (1.0 - intensity), 0.0)).a;
	float plume = smoothstep(0.12, 0.7, cloud) * exp(-15.0 * q.y * q.y);
	float core = exp(-dot(q * vec2(4.5, 13.0), q * vec2(4.5, 13.0)));
	vec3 glow = vec3(1.0, 0.38, 0.075) * plume + vec3(1.15, 1.0, 0.84) * core;
	float mask = smoothstep(0.0, 0.17, UV.x) * (1.0 - smoothstep(0.83, 1.0, UV.x));
	COLOR = vec4(glow, intensity * mask);
}
