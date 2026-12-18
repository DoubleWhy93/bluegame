shader_type spatial;
render_mode cull_disabled;

instance uniform vec4 paint : source_color = vec4(1.0);
uniform sampler2D weather : repeat_enable, filter_linear_mipmap;
varying float fold;

// Keep the hoist fixed. Long folds pass through the cloth while short
// ripples travel faster near the loose trailing edge.
vec3 drape(vec2 uv, float phase, float gust){
	float u = uv.x;
	float v = uv.y-0.5;
	float wave = u*9.4 + phase + v*(0.84+sin(phase*0.36));
	float ripple = sin(19.0*u + phase*1.72 - v*2.4);
	float tension = sin(22.0*v+u*8.0+sin(wave))*sin(u*PI);
	float billow = (0.62+0.38*gust)*sin(wave) + u*0.19*ripple + 0.29*tension;
	return vec3(-u*u*(0.086+0.031*cos(wave)-0.046*gust),
		u*(0.045*cos(wave)-0.143+0.087*gust+0.025*u*ripple),
		u*0.138*billow);
}

void vertex(){
	float seed = MODEL_MATRIX[3].x*0.87 + MODEL_MATRIX[3].z*0.23;
	float gust = 0.5+0.5*sin(TIME*1.8+seed*0.17);
	float phase = seed - TIME*5.5 + 0.52*cos(TIME*1.8+seed*0.17);
	vec3 offset = drape(UV,phase,gust);
	vec3 du = vec3(0.0111,0.0,0.0)+drape(UV+vec2(0.01,0.0),phase,gust)-offset;
	vec3 dv = vec3(0.0,-0.0069,0.0)+drape(UV+vec2(0.0,0.01),phase,gust)-offset;
	NORMAL = normalize(cross(dv,du));
	fold = offset.z*4.6 + NORMAL.x*0.54 - NORMAL.y*0.29;
	VERTEX += offset;
}

void fragment(){
	float hem = min(min(UV.y,1.0-UV.y),min(UV.x,1.0-UV.x));
	float mottling = texture(weather,UV*vec2(0.85,0.57)).g;
	float lint = texture(weather,UV*vec2(3.2,1.7)).r;
	float seam = 1.0-smoothstep(0.005,0.019,abs(hem-0.052));
	float stain = smoothstep(0.45,0.69,0.52*mottling+0.48*lint+0.09*UV.y);
	vec3 fabric = mix(paint.rgb,vec3(0.24,0.16,0.081),0.06+stain*0.26);
	fabric *= clamp(0.29+fold*0.49+0.47*lint+0.22*mottling,0.16,1.21);
	fabric *= 0.56+0.44*smoothstep(0.0,0.044,hem);
	float stripe = 1.0-smoothstep(0.017,0.03,abs(UV.x-0.106));
	fabric = mix(fabric,vec3(0.79,0.68,0.43),stripe*(0.47+0.38*lint));
	fabric = mix(fabric,vec3(0.66,0.53,0.32),seam*0.28);
	ALBEDO = fabric;
	EMISSION = fabric*0.19;
	BACKLIGHT = fabric*0.26;
	ROUGHNESS = 0.95;
}
