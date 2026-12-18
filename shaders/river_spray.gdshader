shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float age = 0.0;
uniform float size = 1.0;
varying float sheen;

void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	float a = TAU*seed.x;
	float t = age-seed.w*0.117;
	float speed = 3.2+6.8*seed.y;
	vec3 v = vec3(cos(a),0.0,sin(a))*(0.5+seed.z*3.8)*(1.2-0.61*seed.y);
	v.y = speed;
	vec3 pos = t*v-vec3(0.0,9.1*t*t,0.0);
	vec3 vel = v-vec3(0.0,18.2*t,0.0);
	vec3 eye = INV_VIEW_MATRIX[2].xyz;
	vec3 across = normalize(cross(vel,eye));
	vec3 along = cross(eye,across);
	float w = (0.014+seed.w*seed.w*0.089)*(1.0-smoothstep(0.0,0.78,t)*0.75);
	vec3 shape = across*VERTEX.x*w+along*VERTEX.y*(w+length(vel)*0.023);
	VERTEX = size*(pos+shape);
	sheen = (t>0.0 && pos.y>0.0) ? 0.52+seed.z*0.47 : 0.0;
}
void fragment() {
	float r = length(UV-0.5);
	ALBEDO = vec3(0.69,0.84,0.87)*sheen;
	ALPHA = sheen*(1.0-smoothstep(0.06,0.5,r))*0.78;
}
