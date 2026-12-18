shader_type spatial;
render_mode unshaded;

uniform sampler2D works : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D ash : repeat_enable, filter_linear_mipmap;
instance uniform vec4 paint : source_color = vec4(0.6,0.6,0.6,1.0);
instance uniform float damage = 0.0;
instance uniform vec3 breach = vec3(0.0);
instance uniform float workshop = 0.0;
instance uniform vec3 weld = vec3(0.0);
instance uniform vec4 region = vec4(0.0,0.0,0.5,1.0);

// Coordinates follow the sloping shutter sill in the workshop atlas.
vec3 interior(vec3 base, vec2 p, float power, float grain, float side) {
	if (min(p.x,p.y) < 0.0 || max(p.x,p.y) > 1.0) return base;
	float edge = smoothstep(0.0,0.06,min(min(p.x,1.0-p.x),min(p.y,1.0-p.y)));
	float floor_y = p.y + (p.x-0.5)*0.24;
	float floor_mask = smoothstep(0.55,0.59,floor_y);
	vec2 lamp = p - vec2(0.47 + side*0.14,0.18);
	float glow = exp(-dot(lamp,lamp)*10.0);
	float bulb = 1.0-smoothstep(0.026,0.067,length(lamp*vec2(0.85,1.8)));
	float beam = smoothstep(0.03,0.09,abs(fract(p.x*4.0+0.16)-0.5));
	float wall = mix(0.15,1.0,beam) * (0.45+grain);
	float tracks = min(abs(p.x + p.y*0.49-0.57),abs(p.x+p.y*0.49-0.94));
	float rail = 1.0-smoothstep(0.009,0.039,tracks);
	float pool = exp(-pow(abs(p.x+p.y*0.49-0.79)*3.2,2.0));
	float reflection = pool * (0.19+grain*0.71) * (1.0-rail*0.85);
	vec3 amber = vec3(1.0,0.39,0.083);
	vec3 inside = base + amber * power * mix(glow*wall*0.42,reflection*0.48,floor_mask);
	inside += power * (vec3(1.0,0.78,0.39)*bulb*2.3 + amber*glow*0.08);
	return mix(base,inside,edge);
}

void fragment() {
	vec4 stone = texture(works,region.xy+UV*region.zw);
	// Only the saturated cyan fascia belongs to the owner.
	float stripe = smoothstep(0.024,0.16,min(stone.g,stone.b)-stone.r)
		* smoothstep(0.045,0.19,stone.b-stone.r);
	float soot = texture(ash,UV*1.6).g;
	float fleck = texture(ash,UV*vec2(6.9,3.7)).g;
	float runoff = texture(ash,UV*vec2(5.8,0.79)).r;
	float stain = smoothstep(0.47,0.71,0.53*runoff+0.47*fleck);
	vec3 enamel = mix(paint.rgb,vec3(0.24,0.19,0.145),0.13+0.37*stain);
	enamel *= (0.19+0.77*stone.b) * (0.56+0.86*fleck);
	vec3 colour = mix(stone.rgb,enamel,stripe);
	colour *= (0.78 + 0.38*soot + 0.14*fleck) * (1.0-vec3(0.18,0.25,0.29)*stain);
	colour *= 1.0 - 0.44*smoothstep(0.73,0.96,UV.y + 0.18*(runoff-0.5));
	float charred = smoothstep(0.12,0.76,damage*(1.0+soot-UV.y*0.85));
	if (damage>0.0) charred *= 0.52+0.48*stain;
	colour = mix(colour,colour*vec3(0.1,0.075,0.068)+vec3(0.008),charred);
	ALBEDO = colour * mix(0.45,0.83,smoothstep(0.0,0.29,1.0-UV.y));
	if (workshop > 0.0) {
		vec2 bay = (UV-vec2(0.115,0.718))/vec2(0.171,0.124);
		vec2 door = (UV-vec2(0.382,0.774))/vec2(0.184,0.129);
		bay.y -= bay.x*0.29;
		door.y -= door.x*0.31;
		float power = workshop*(1.0-charred);
		ALBEDO = interior(ALBEDO,bay,power,fleck,0.0);
		ALBEDO = interior(ALBEDO,door,power*0.86,fleck,1.0);
		if (weld.z > 0.0) {
			vec2 delta = (UV - weld.xy) * vec2(1.22,1.0);
			float r2 = dot(delta,delta);
			float spark = exp(-r2*9600.0)*2.1 + exp(-r2*298.0)*0.37;
			ALBEDO += vec3(0.43,0.72,1.0)*spark*weld.z*(1.0-charred);
		}
	}
	if (damage>0.0 && breach.y>0.0) {
		vec2 local = (UV-breach.xy)*vec2(1.0,0.85);
		local.x += min(0.0,local.y)*0.29;
		float scale = 0.068+damage*0.129;
		float d = length(local*vec2(1.0,1.28))/scale;
		float fracture = texture(ash,UV*vec2(2.2,4.7)).g;
		float rim = d+0.96*(soot-0.5)+0.67*(fracture-0.5)+0.48*(fleck-0.5);
		float burn = 1.0-smoothstep(0.19,1.28,rim);
		float cavity = 1.0-smoothstep(0.21,0.34,rim);
		float heat = breach.z;
		vec3 ember = vec3(1.0,0.186,0.021);
		ALBEDO = mix(ALBEDO,vec3(0.013,0.009,0.007)*(0.21+fleck),burn*smoothstep(0.0,0.24,damage));
		float seam = smoothstep(0.48,0.66,fracture+0.26*(fleck-0.5));
		ALBEDO += heat*ember*(0.39*cavity+0.47*seam*burn);
		ALBEDO += heat*exp(-1.67*d*d)*vec3(1.0,0.27,0.054)*(0.098+stone.r*1.3);
	}
	ALPHA = stone.a;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
}
