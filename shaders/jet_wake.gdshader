shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform bool hot = false;

void fragment() {
	float t = UV.y;
	float wave = sin(19.0*t - 32.0*TIME);
	float x = abs(UV.x*2.0 - 1.0 + wave*t*0.13);
	if (hot) {
		float core = 1.0-smoothstep(0.0,1.0-0.8*t,x);
		ALBEDO = mix(vec3(2.6,1.35,0.38),vec3(0.92,0.23,0.055),t);
		ALPHA = core*(1.0-t)*(0.84+wave*0.13);
	} else {
		float mist = 1.0-smoothstep(0.0,0.35+0.65*t,x);
		ALBEDO = vec3(0.68,0.74,0.78);
		ALPHA = mist*smoothstep(0.0,0.07,t)*(1.0-t)*0.41;
	}
}
