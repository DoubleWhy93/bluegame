shader_type canvas_item;

uniform sampler2D grass : repeat_enable, filter_linear_mipmap;
uniform sampler2D soil : repeat_enable, filter_linear_mipmap;
uniform sampler2D grass_relief : repeat_enable, filter_linear_mipmap;
uniform sampler2D soil_relief : repeat_enable, filter_linear_mipmap;
uniform sampler2D terrain_normals : filter_linear_mipmap;
uniform vec2 terrain_origin;
uniform vec2 terrain_size;
uniform float pixels_per_metre;
uniform int columns = 0;
varying vec2 map_pixel;

void vertex() {
	// The scene's canvas coordinates are already projected into isometric pixels.
	map_pixel = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	if (columns > 0) {
		// Fade the edge of each high-resolution crop into the original terrain.
		vec2 edge = abs(fract(UV * float(columns)) - 0.5);
		COLOR.a *= 1.0 - smoothstep(0.25, 0.49, length(edge));
	} else {
		// Restore local contrast lost when the broad terrain bake is magnified.
		vec3 blurred = textureLod(TEXTURE, UV, 1.35).rgb;
		vec3 fine = texture(TEXTURE, UV).rgb;
		COLOR.rgb *= 1.0 + clamp((fine - blurred) / max(fine, vec3(0.18)), vec3(-0.18), vec3(0.18)) * 0.55;
	}
	NORMAL_MAP = texture(terrain_normals, (map_pixel + terrain_origin) / terrain_size).rgb;
	vec2 p = map_pixel / pixels_per_metre;
	vec2 ground = vec2(p.x + 2.0*p.y, 2.0*p.y - p.x) * 0.70710678;
	// Match the scale of the surface texture to the projection, including
	// the high resolution village overlays. Rotate the two tile grids apart.
	vec2 turf_uv = ground / 13.0;
	vec2 soil_uv = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * ground / 18.0;
	vec3 turf = texture(grass, turf_uv).rgb;
	vec3 dirt = texture(soil, soil_uv).rgb;
	float blades = turf.g - texture(grass, turf_uv, 3.4).g;
	float grit = dirt.r - texture(soil, soil_uv, 3.1).r;
	float green = smoothstep(-0.028, 0.038, COLOR.g - COLOR.r + blades * 0.22);
	float dry = smoothstep(0.02, 0.11, COLOR.r - COLOR.b);
	float water = smoothstep(0.045, 0.15, min(COLOR.b, COLOR.g) - COLOR.r);
	float land = (1.0 - water) * max(green, dry);
	// Grazing light picks out clods and tufts. Leave the baked normals
	// intact for transient lighting from passing units and explosions.
	vec2 grass_n = texture(grass_relief, turf_uv).rg * 2.0 - 1.0;
	vec2 soil_n = texture(soil_relief, soil_uv).rg * 2.0 - 1.0;
	float rough = mix(dot(soil_n, vec2(-0.7, 0.71)), dot(grass_n, vec2(-0.13, 0.99)), green);
	float detail = mix(grit * 1.65, blades * 2.05, green) + rough * 0.46;
	vec3 base = COLOR.rgb;
	float light = dot(base, vec3(0.29, 0.60, 0.11));
	vec3 meadow = mix(vec3(0.69, 0.90, 0.68), vec3(1.09, 1.01, 0.73), smoothstep(0.24, 0.56, light + blades));
	float meadow_light = mix(light, 0.38, 0.32 * smoothstep(0.13, 0.27, light));
	base = mix(base, meadow * meadow_light, 0.65 * green * land);
	base *= 1.0 + land * clamp(detail, -0.36, 0.39);
	// Break up the baked blue patches with long horizontal reflections.
	vec2 ripple_uv = p * vec2(0.047, 0.43);
	float ripples = texture(soil, ripple_uv).r - texture(soil, ripple_uv, 2.6).r;
	vec3 river = vec3(0.19, 0.30, 0.31) + (light - 0.29) * 0.51;
	river += ripples * 0.42 + smoothstep(0.13, 0.26, ripples) * 0.17;
	COLOR.rgb = mix(base, river, water);
}
