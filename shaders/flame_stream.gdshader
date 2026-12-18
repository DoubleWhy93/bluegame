shader_type canvas_item;
render_mode unshaded;

instance uniform float age = 0.0;
instance uniform float lift = 1.0;

float hash(vec2 k) {
	vec3 q = fract(k.xyx*vec3(0.1031,0.1030,0.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float cloud(vec2 p) {
	vec2 j = floor(p);
	vec2 f = smoothstep(vec2(0.0),vec2(1.0),fract(p));
	return mix(mix(hash(j),hash(j+vec2(1,0)),f.x),
		mix(hash(j+vec2(0,1)),hash(j+vec2(1,1)),f.x),f.y);
}

void fragment(){
	float x = UV.x;
	float y = UV.y-0.5 + lift*x*x*0.135;
	float t = mod(TIME,256.0);
	vec2 p = vec2(x*8.0-t*15.0,y*6.0);
	float roll = cloud(p);
	float detail = cloud(p*2.6+vec2(0.0,t*2.9));
	float wisps = cloud(p*5.7+detail*1.8);
	y += (roll-0.5)*x*0.25;
	float width = 0.021+x*(0.075+0.23*roll);
	float d = abs(y)/width;
	float density = 1.0-d+0.54*(detail-0.5)+0.39*(wisps-0.5);
	float heat = density*0.69 + 0.49 - x*0.48;
	float front = age*2.4 + 0.14*(detail-0.5);
	float life = smoothstep(-0.09,0.05,front-x)*(1.0-smoothstep(0.48,0.81,front-x));
	float opacity = life*smoothstep(-0.22,0.33,density)*(1.0-smoothstep(0.78,1.0,x));
	vec3 col = mix(vec3(0.64,0.068,0.016),vec3(1.0,0.39,0.038),smoothstep(0.1,0.53,heat));
	col = mix(col,vec3(1.0,0.92,0.52),smoothstep(0.51,0.93,heat));
	COLOR = vec4(col,opacity*0.95);
}
