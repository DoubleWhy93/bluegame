shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_always;
// River surface: two scrolling normal maps, colour and opacity from how deep the water is, foam at the shore.

uniform vec3 shallow_color : source_color = vec3(0.2, 0.29, 0.22);
uniform vec3 deep_color : source_color = vec3(0.04, 0.11, 0.1);
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform vec2 flow = vec2(0.0, 0.05);

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv1 = wp.xz * 0.11 + flow * TIME;
	vec2 uv2 = wp.xz * 0.07 + vec2(0.03, 0.08) * TIME;
	NORMAL_MAP = normalize(texture(normal_a, uv1).rgb + texture(normal_b, uv2).rgb - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.7;

	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	view.xyz /= view.w;
	float thickness = max(VERTEX.z - view.z, 0.0);
	float t = 1.0 - exp(-thickness * 1.6);

	float foam = (1.0 - smoothstep(0.0, 0.18, thickness)) * (0.6 + 0.4 * sin(TIME * 2.0 + wp.x * 3.0 + wp.z * 2.0));
	ALBEDO = mix(mix(shallow_color, deep_color, t), vec3(0.85, 0.88, 0.86), foam * 0.6);
	ALPHA = clamp(mix(0.35, 0.92, t) + foam * 0.4, 0.0, 1.0);
	ROUGHNESS = mix(0.04, 0.5, foam);
	METALLIC = 0.0;
	SPECULAR = 0.7;
}
