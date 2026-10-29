shader_type canvas_item;
// Soft dark edges over the 3D view.

uniform float strength = 0.45;
uniform float softness = 0.55;

void fragment() {
	vec2 d = (UV - 0.5) * vec2(1.0, 0.8);
	float v = smoothstep(0.75 - softness, 0.75, length(d) * 1.2);
	COLOR = vec4(0.03, 0.025, 0.02, v * strength);
}
