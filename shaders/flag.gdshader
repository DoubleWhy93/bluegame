shader_type spatial;
render_mode cull_disabled;
// Cloth flag waving in the wind. The mesh is a subdivided quad whose left edge (x = -0.5) is fixed at the pole.

uniform vec3 color : source_color = vec3(0.2, 0.5, 1.0);
uniform float wave = 0.12;

void vertex() {
	float k = VERTEX.x + 0.5;
	float phase = TIME * 4.0 - VERTEX.x * 6.0;
	VERTEX.z += sin(phase) * wave * k;
	VERTEX.y += cos(phase * 0.7) * wave * 0.25 * k;
	NORMAL = normalize(vec3(-cos(phase) * wave * k * 6.0, 0.0, 1.0));
}

void fragment() {
	float folds = 0.85 + 0.15 * sin(UV.x * 18.0 - TIME * 4.0);
	ALBEDO = color * folds;
	ROUGHNESS = 0.85;
	BACKLIGHT = color * 0.3;
}
