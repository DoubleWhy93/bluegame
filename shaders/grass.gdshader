shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
// Grass clump blades (built in scripts/terrain.gd). Vertex colour alpha = height along the blade (0 root, 1 tip).
// Instance colour tints each clump. Sways in the wind, more at the tips.

uniform vec3 root_color : source_color = vec3(0.24, 0.27, 0.11);
uniform vec3 tip_color : source_color = vec3(0.62, 0.62, 0.34);
uniform float wind_strength = 0.12;
uniform vec2 wind_dir = vec2(0.8, 0.6);

varying float tip;
varying vec3 tint;

void vertex() {
	tip = COLOR.a;
	tint = INSTANCE_CUSTOM.rgb;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = sin(TIME * 1.7 + wp.x * 0.35 + wp.z * 0.25) * 0.6 + sin(TIME * 3.1 + wp.x * 1.3) * 0.25;
	vec3 offset = vec3(wind_dir.x, 0.0, wind_dir.y) * gust * wind_strength * tip * tip;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(offset, 0.0)).xyz;
}

void fragment() {
	ALBEDO = mix(root_color, tip_color, tip) * tint;
	ROUGHNESS = 0.9;
	AO = mix(0.65, 1.0, tip);
	AO_LIGHT_AFFECT = 0.5;
	BACKLIGHT = vec3(0.25, 0.3, 0.1) * tip;
}
