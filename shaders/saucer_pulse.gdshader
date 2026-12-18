shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec3 tint : source_color;
uniform float strength = 1.0;

void fragment() {
	float x = abs(UV.x*2.0-1.0);
	float cap = exp(-UV.y*27.0)+exp(-(1.0-UV.y)*23.0);
	float halo = exp(-x*x*6.0);
	float core = 1.0-smoothstep(0.025,0.09,x/max(0.2,strength));
	ALBEDO = tint*(halo*(0.8+cap*3.0)+exp(-x*9.0))+vec3(2.5)*core;
	ALPHA = strength;
}
