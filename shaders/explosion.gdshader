shader_type canvas_item;
render_mode unshaded;

// Follow the sheet frame rather than wall time so pausing freezes the whole plume.
uniform sampler2D billow : filter_linear, repeat_disable;
instance uniform float variation = 0.0;

void fragment() {
	vec2 tile = UV * 8.0;
	vec2 p = fract(tile);
	float frame = floor(tile.y) * 8.0 + floor(tile.x);
	float age = clamp((frame - 9.0) / 54.0, 0.0, 1.0);
	vec2 flow = vec2(variation * 0.08, age * 0.32);
	float rolls = texture(billow, p * 0.91 + flow + vec2(0.04, -0.12)).a;
	float wisps = texture(billow, fract(p * 2.85 + flow * 1.5)).a;
	float fire = smoothstep(0.04, 0.31, COLOR.r - COLOR.b);
	float cooling = 1.0 - smoothstep(0.12, 0.52, age);
	float fuel = 0.42 * rolls + 0.32 * wisps + 0.66 * p.y;
	float heat = fire * cooling * smoothstep(0.38, 0.88, fuel);
	vec3 smoke = vec3(0.105, 0.092, 0.086) + vec3(0.27, 0.25, 0.24) *
		(0.56 * COLOR.g + 0.33 * rolls + 0.28 * wisps + 0.44 * age);
	vec3 flame = mix(vec3(0.76, 0.16, 0.035), vec3(1.0, 0.52, 0.10), smoothstep(0.41, 0.78, fuel));
	flame = mix(flame, vec3(1.0, 0.94, 0.70), smoothstep(0.75, 1.04, fuel) * cooling);
	COLOR.rgb = mix(smoke, flame, heat);
	COLOR.a *= mix(0.82, 1.0, heat) * (1.0 - smoothstep(0.62, 1.0, age));
}
