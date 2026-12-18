shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;

instance uniform bool highlighted = false;
instance uniform bool emplacement = false;
instance uniform vec4 owner_colour : source_color = vec4(0.0);

void fragment() {
	vec2 p = (UV-0.5)*3.56;
	// Soft contact directly below the vehicle, even under a tree canopy.
	vec2 d = abs(p)-vec2(0.51,0.90);
	float edge = length(max(d,vec2(0.0)));
	float shade = 0.61*(1.0-smoothstep(0.0,0.45,edge));
	float ring = 0.0;
	if (highlighted) {
		float r = length(p)-1.56;
		float aa = max(fwidth(r),0.003);
		float width = max(0.021,aa*0.7);
		ring = 0.91*(1.0-smoothstep(width-0.5*aa,width+0.5*aa,abs(r)));
	}
	ALBEDO = mix(vec3(0.008,0.005,0.004),vec3(0.14,0.94,0.36),ring);
	ALPHA = max(ring,shade);
	if (emplacement) {
		float radius = length(p);
		float arc = owner_colour.a*(1.0-smoothstep(0.012,0.039,abs(radius-1.04)));
		float base = 0.79*(1.0-smoothstep(0.79,1.25,radius));
		ALBEDO = mix(vec3(0.012,0.009,0.006),owner_colour.rgb,0.65*arc);
		ALPHA = max(base,arc*0.86);
	}
}
