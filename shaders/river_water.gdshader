shader_type spatial;
uniform sampler2D waves : repeat_enable, filter_linear_mipmap;
uniform sampler2D fields : repeat_disable, filter_linear_mipmap;
uniform sampler2D bed : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 extent;
uniform vec4 crossing_0;
uniform vec4 crossing_1;
uniform vec4 crossing_2;
uniform float crossing_0_length;
uniform float crossing_1_length;
uniform float crossing_2_length;
varying vec2 ground;

// The current flows east. Foam gathers around the upstream nose, separates
// behind the timber, and breaks into short curling streaks downstream.
vec2 wake(vec4 span,float run,vec2 pos,vec2 noise) {
	vec2 q = pos-span.xy;
	if (run<=0.0 || q.y<0.0 || q.y>run || abs(q.x)>span.z+4.8) return vec2(0.0);
	float pier = round(q.y/span.w);
	if (pier<1.0 || pier*span.w>=run-0.01) return vec2(0.0);
	q.y -= pier*span.w;
	q.x -= sign(q.x)*span.z;
	float clock = TIME*2.25+span.x+4.1*pier;
	float trail = smoothstep(0.0,0.94,q.x);
	q.y += 0.17*noise.x+trail*(0.13*sin(3.8*q.x-clock)+0.065*sin(6.5*q.x-clock*1.27));
	float dist = length(q)+noise.y*0.12;
	float collar = 1.0-smoothstep(0.018,0.128,abs(dist-0.22));
	float width = 0.16+max(q.x,0.0)*0.16;
	float edge = abs(q.y)-width+noise.y*(0.16+trail*0.66);
	float strip = (1.0-smoothstep(0.008,0.095+trail*0.095,abs(edge)))*smoothstep(-0.11,0.23,q.x);
	float fade = 1.0-smoothstep(0.25,4.4,q.x);
	float crest = smoothstep(-0.25,0.91,sin(q.x*8.0-clock*2.1+noise.x*12.0+q.y*3.2));
	float froth = collar+strip*fade*(0.32+0.52*crest);
	float churn = (1.0-smoothstep(0.0,0.41,edge))*smoothstep(-0.23,0.2,q.x)*fade;
	return vec2(froth,churn);
}
void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
}
void fragment() {
	// Break up the reflected sky with broad ripples and smaller cross currents.
	vec2 across = vec2(ground.x-ground.y,ground.x+ground.y);
	vec2 swell = texture(waves,across*vec2(0.023,0.074)-TIME*vec2(0.009,0.017)).rg-0.5;
	vec2 riffle = texture(waves,across*vec2(0.083,0.24)+swell*0.025-TIME*vec2(0.021,-0.04)).rg-0.5;
	vec2 slope = swell*0.65 + riffle;
	float level = texture(fields,ground/extent).a;
	float deep = smoothstep(0.36,0.93,level+slope.x*0.24);
	vec3 gravel = texture(bed,ground*0.34+slope*0.06).rgb;
	float cloud = texture(bed,ground*0.033+slope*0.21).g;
	vec3 shallows = vec3(0.025,0.058,0.046) + gravel*vec3(0.48,0.59,0.39);
	vec3 sky = mix(vec3(0.022,0.070,0.082),vec3(0.147,0.238,0.282),
		smoothstep(0.035,0.31,cloud+slope.y*0.75));
	float gleam = smoothstep(0.14,0.32,slope.y + slope.x*0.2) * smoothstep(-0.07,0.17,riffle.x);
	float foam = (1.0-smoothstep(0.0,0.08,abs(level-0.49+slope.y*0.32))) * smoothstep(0.01,0.135,slope.x);
	vec2 eddy = wake(crossing_0,crossing_0_length,ground,slope)
		+wake(crossing_1,crossing_1_length,ground,slope)
		+wake(crossing_2,crossing_2_length,ground,slope);
	eddy *= smoothstep(0.37,0.59,level);
	vec2 flow = ground-vec2(TIME*0.64,0.0);
	float bubbles = texture(bed,flow*vec2(0.23,0.61)+swell*0.15).r;
	float fizz = smoothstep(0.065,0.28,bubbles+riffle.y*0.65);
	float froth = eddy.x*(0.11+0.93*fizz);
	sky = mix(sky,vec3(0.11,0.27,0.24),eddy.y*(0.21+0.46*fizz));
	// Broken, dark waterline below the exposed bank.
	float rim = 1.0-smoothstep(0.36,0.55,level+slope.y*0.36+gravel.g*0.22);
	shallows = mix(shallows,vec3(0.036,0.039,0.018),rim*0.82);
	ALBEDO = mix(shallows,sky,deep) + vec3(0.18,0.22,0.16)*foam
		+ vec3(0.81,0.66,0.46)*gleam*(0.19+deep);
	ALBEDO = mix(ALBEDO,vec3(0.54,0.65,0.58),clamp(froth,0.0,0.84));
	ROUGHNESS = 0.81;
	SPECULAR = 0.05;
}
