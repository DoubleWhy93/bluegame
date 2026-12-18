shader_type spatial;
render_mode cull_disabled, unshaded, depth_draw_never;

instance uniform float phase = 0.0;
instance uniform float blades = 4.0;

void fragment() {
	vec2 p = UV*2.0-1.0;
	float r = length(p);
	float angle = atan(p.y,p.x+0.00001)-phase;
	float sector = TAU/blades;
	float arc = mod(angle+sector*0.5,sector)-sector*0.5;
	// Integrate the blade silhouette over a short shutter interval. Near
	// the hub the spar remains crisp, while the tips sweep a wider arc.
	float width = 0.032/max(0.1,r);
	float core = 1.0-smoothstep(width*0.56,width+0.081,abs(arc));
	float trail = 1.0-smoothstep(0.0,0.54,abs(arc+0.18));
	float mask = smoothstep(0.045,0.094,r)*(1.0-smoothstep(0.965,1.0,r));
	float tip = smoothstep(0.899,0.913,r);
	vec3 steel = mix(vec3(0.041,0.046,0.039),vec3(0.012,0.013,0.014),smoothstep(0.13,0.31,r));
	ALBEDO = mix(steel,vec3(0.48,0.32,0.09),tip);
	ALPHA = mask*min(0.96,0.045+0.15*trail+core*(0.79-0.39*r));
}
