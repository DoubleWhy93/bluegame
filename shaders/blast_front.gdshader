shader_type canvas_item;
render_mode unshaded;

instance uniform float age = 0.0;
instance uniform float variation = 0.0;

float hash(vec2 p) {
	vec3 h = fract(p.xyx*vec3(0.1031,0.1030,0.0973));
	h += dot(h,h.yzx+33.33);
	return fract((h.x+h.y)*h.z);
}

float field(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0),vec2(1.0),fract(p));
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
		mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

void fragment() {
	vec2 p = vec2(UV.x-0.5,0.78-UV.y);
	float spread = 1.0-exp(-age*9.0);
	float scale = 0.043 + 0.18*spread + 0.064*age;
	vec2 centre = vec2(age*age*0.105,0.035+spread*0.09+age*0.27);
	vec2 q = (p-centre)/scale;
	q.x *= 0.81 + 0.19*smoothstep(0.13,0.52,age);
	// Lift the centre faster than the edges, then roll the cap outwards.
	float rise = smoothstep(0.06,0.72,age);
	vec2 drift = q + vec2(variation*19.0,-age*1.04);
	drift.y -= rise*0.51*exp(-2.3*q.x*q.x);
	drift.x -= rise*q.x*smoothstep(-0.6,0.97,q.y)*0.46;
	float roll = field(drift*2.45);
	float twist = field(drift.yx*2.17+vec2(13.7,5.1));
	vec2 warped = drift+vec2(roll-0.5,twist-0.5)*0.24;
	float curl = field(warped*5.6);
	float fine = field(warped*14.0+vec2(curl,-twist)*1.37);
	float fractal = field(warped*29.0+vec2(fine,curl)*1.88);
	float grain = roll*0.46 + curl*0.29 + fine*0.16 + fractal*0.09;
	// Each rising pocket cools from the rim, leaving hot seams between folds.
	vec2 flow = q+vec2(roll-0.5,curl-0.5)*rise*0.37;
	float body = 0.84-length(flow*vec2(0.91,1.02));
	vec2 slope = flow*0.57;
	for (int i=0; i<7; i++) {
		float id = float(i);
		float a = id*2.4 + variation*3.1;
		vec2 axis = vec2(cos(a),sin(a));
		vec2 delta = flow - axis*(0.36+0.37*spread+0.14*sin(id+variation));
		float cap = 0.42 + 0.11*sin(id*7.7 + variation) - length(delta);
		// Blend the surface slopes too, avoiding sharp cut lines between lobes.
		float h = clamp(0.5+0.5*(cap-body)/0.22,0.0,1.0);
		body = mix(body,cap,h)+0.22*h*(1.0-h);
		slope = mix(slope,delta,h);
	}
	body += (grain-0.5)*(0.74+rise*0.46);
	float density = smoothstep(-0.19,0.17,body-0.21*rise);
	float light = dot(slope,vec2(-0.8,0.6));
	// Derivatives of the moving folds catch light on the sun-facing side.
	float pixel = max(length(dFdx(q)),0.0001);
	float bulge = 0.69*roll+0.31*curl;
	vec2 fold = vec2(dFdx(bulge),dFdy(bulge))/pixel;
	float sun = dot(normalize(vec3(fold,1.7)),vec3(0.8,0.6,0.0));
	float burn = 1.0 - smoothstep(0.08,0.52,age);
	float heat = body*0.55 + (grain-0.45)*0.98 + 0.2*curl + burn*0.91 - 0.82;
	float scattering = 0.12+light*0.63+grain*0.36+age*0.17+0.26*(fine-0.5);
	scattering += 0.17*sun + 0.18*smoothstep(0.05,1.1,q.y);
	vec3 ash = mix(vec3(0.075,0.067,0.064),vec3(0.65,0.59,0.52),clamp(scattering,0.0,1.0));
	ash += vec3(0.46,0.112,0.018)*smoothstep(0.32,0.77,curl)*(1.0-smoothstep(0.13,0.63,age))*(1.0-smoothstep(-0.6,0.58,q.y));
	vec3 fire = mix(vec3(0.82,0.135,0.014),vec3(1.0,0.53,0.055),smoothstep(-0.06,0.32,heat));
	fire = mix(fire,vec3(1.0,0.985,0.83),smoothstep(0.29,0.69,heat));
	vec3 color = mix(ash,fire,smoothstep(-0.23,0.16,heat)*sqrt(burn));
	color += vec3(0.41,0.22,0.09)*exp(-age*21.0);
	vec2 border = smoothstep(vec2(0.0),vec2(0.09),min(UV,1.0-UV));
	float fade = (1.0-smoothstep(0.21,1.0,age))*border.x*border.y;
	COLOR = vec4(color,density*fade*smoothstep(-0.16,-0.025,p.y));
}
