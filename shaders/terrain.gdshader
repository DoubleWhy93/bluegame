shader_type spatial;
// Ground: blends grass / dirt / rock / sand PBR sets.
// mask_tex (one pixel = 1/4 cell): R = water (ground sinks into a riverbank), B = worn dirt (roads, around buildings).

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform vec2 map_size_world = vec2(80.0, 48.0);
uniform float bank_depth = 0.9;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

uniform sampler2D grass_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_arm : filter_linear_mipmap_anisotropic, repeat_enable;

uniform float grass_scale = 0.14;
uniform float dirt_scale = 0.18;
uniform float rock_scale = 0.12;
uniform float sand_scale = 0.2;

varying vec3 wpos;

vec4 mask_at(vec2 xz) {
	return textureLod(mask_tex, xz / map_size_world, 0.0);
}

// Water amount with a noisy, irregular shoreline.
float water_at(vec2 xz) {
	float w = mask_at(xz).r;
	float n = textureLod(noise_tex, xz * 0.045, 0.0).r - 0.5;
	return clamp(w + n * 0.9 * (1.0 - abs(w * 2.0 - 1.0)), 0.0, 1.0);
}

float height_at(vec2 xz) {
	return -smoothstep(0.1, 0.8, water_at(xz)) * bank_depth;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += height_at(wpos.xz);
	float e = 0.4;
	float hx = height_at(wpos.xz + vec2(e, 0.0)) - height_at(wpos.xz - vec2(e, 0.0));
	float hz = height_at(wpos.xz + vec2(0.0, e)) - height_at(wpos.xz - vec2(0.0, e));
	NORMAL = normalize(vec3(-hx, 2.0 * e, -hz));
}

void blend(inout vec3 alb, inout vec3 nor, inout vec3 arm, sampler2D d, sampler2D n, sampler2D a, vec2 uv, float w) {
	if (w <= 0.001) {
		return;
	}
	alb = mix(alb, texture(d, uv).rgb, w);
	nor = mix(nor, texture(n, uv).rgb, w);
	arm = mix(arm, texture(a, uv).rgb, w);
}

void fragment() {
	vec2 xz = wpos.xz;
	vec4 m = mask_at(xz);
	float n_lo = texture(noise_tex, xz * 0.018).r;
	float n_hi = texture(noise_tex, xz * 0.09 + vec2(0.37, 0.71)).r;

	// Rotate grass UVs per region a little to hide tiling.
	vec2 guv = xz * grass_scale;
	vec3 alb = texture(grass_diff, guv).rgb;
	vec3 nor = texture(grass_nor, guv).rgb;
	vec3 arm = texture(grass_arm, guv).rgb;

	float w_dirt = clamp(smoothstep(0.55, 0.75, n_lo) * 0.7 + smoothstep(0.15, 0.65, m.b + (n_hi - 0.5) * 0.35), 0.0, 1.0);
	float w_rock = smoothstep(0.68, 0.82, n_hi) * (1.0 - m.b) * 0.75;
	float water = water_at(xz);
	float w_sand = smoothstep(0.05, 0.4, water + (n_hi - 0.5) * 0.2);

	blend(alb, nor, arm, dirt_diff, dirt_nor, dirt_arm, xz * dirt_scale, w_dirt);
	blend(alb, nor, arm, rock_diff, rock_nor, rock_arm, xz * rock_scale, w_rock);
	blend(alb, nor, arm, sand_diff, sand_nor, sand_arm, xz * sand_scale, w_sand);

	// Large-scale brightness variation and wet, darker soil on the riverbank.
	alb *= mix(0.82, 1.12, texture(noise_tex, xz * 0.006).r);
	alb *= mix(1.0, 0.55, smoothstep(0.4, 0.9, water));

	ALBEDO = alb;
	NORMAL_MAP = nor;
	AO = arm.r;
	ROUGHNESS = mix(arm.g, 0.35, smoothstep(0.55, 1.0, water));
	METALLIC = 0.0;
}
