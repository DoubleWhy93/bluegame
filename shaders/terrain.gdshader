shader_type spatial;
// Ground: European countryside in the style of WWII RTS games.
// Meadow grass, muddy tracks, wet riverbank mud and ploughed fields, blended by a painted mask.
// mask_tex (one pixel = 1/4 cell): R = water (ground sinks into a bank), G = ploughed field, B = mud track.

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform vec2 map_size_world = vec2(80.0, 48.0);
uniform float bank_depth = 0.9;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

uniform sampler2D grass_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass2_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wet_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wet_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wet_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field_arm : filter_linear_mipmap_anisotropic, repeat_enable;

uniform float grass_scale = 0.22;
uniform float mud_scale = 0.2;
uniform float wet_scale = 0.25;
uniform float field_scale = 0.65;
uniform vec3 grass_tint : source_color = vec3(0.92, 1.0, 0.82);
uniform vec3 mud_tint : source_color = vec3(0.78, 0.74, 0.68);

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
	float n_lo = texture(noise_tex, xz * 0.015).r;
	float n_mid = texture(noise_tex, xz * 0.05 + vec2(0.37, 0.71)).r;
	float n_hi = texture(noise_tex, xz * 0.16 + vec2(0.13, 0.29)).r;

	// Meadow: two grass scans mixed in large patches.
	vec2 guv = xz * grass_scale;
	vec3 alb = mix(texture(grass_diff, guv).rgb, texture(grass2_diff, xz * grass_scale * 0.8 + 0.5).rgb, smoothstep(0.4, 0.65, n_lo));
	alb *= grass_tint;
	vec3 nor = texture(grass_nor, guv).rgb;
	vec3 arm = texture(grass_arm, guv).rgb;

	float water = water_at(xz);
	float w_field = smoothstep(0.35, 0.7, m.g + (n_hi - 0.5) * 0.25);
	float w_mud = smoothstep(0.4, 0.7, m.b + (n_mid - 0.5) * 0.45);
	// A few churned, muddy patches out in the open.
	w_mud = max(w_mud, smoothstep(0.7, 0.85, n_mid) * 0.8 * (1.0 - m.g));
	float w_wet = smoothstep(0.05, 0.35, water + (n_hi - 0.5) * 0.2);

	blend(alb, nor, arm, field_diff, field_nor, field_arm, xz * field_scale, w_field);
	blend(alb, nor, arm, mud_diff, mud_nor, mud_arm, xz * mud_scale, w_mud);
	// Pull the reddish mud scan toward a cooler, greyer brown.
	vec3 mud_grey = vec3(dot(alb, vec3(0.3, 0.59, 0.11)));
	alb = mix(alb, mix(alb, mud_grey, 0.45) * mud_tint * 1.15, w_mud);
	blend(alb, nor, arm, wet_diff, wet_nor, wet_arm, xz * wet_scale, w_wet);

	alb *= mix(0.85, 1.1, texture(noise_tex, xz * 0.006).r);
	alb *= mix(1.0, 0.6, smoothstep(0.4, 0.9, water));

	ALBEDO = alb;
	NORMAL_MAP = nor;
	AO = arm.r;
	// Mud reads wet and shiny, grass stays matte.
	ROUGHNESS = mix(arm.g, 0.42, max(w_mud * 0.6, smoothstep(0.3, 1.0, water)));
	METALLIC = 0.0;
}
