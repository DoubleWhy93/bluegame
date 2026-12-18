shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform bool powered = false;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	float age = UV.y;
	float swirl = sin(world.x*5.2+world.y*7.2+world.z*3.8-TIME*2.0);
	float x = abs(UV.x*2.0-1.0+age*0.21*swirl);
	float haze = 1.0-smoothstep(0.0,0.94+0.06*swirl,x);
	float fire = exp(-age*(powered ? 13.0 : 34.0))*exp(-x*x*4.0);
	if (!powered) { fire *= 0.52; }
	float wisps = 0.68+0.19*swirl+0.13*sin(world.y*13.0+world.x*19.0);
	vec3 ash = mix(vec3(0.26,0.228,0.2),vec3(0.68,0.65,0.57),age);
	ALBEDO = ash*wisps+vec3(4.0,1.32,0.26)*fire+vec3(2.2,1.85,1.2)*fire*fire;
	ALPHA = min(1.0,fire*3.4+haze*wisps*(powered ? 0.64 : 0.29)*(1.0-age));
}
