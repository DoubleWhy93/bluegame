shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform sampler2D waves : repeat_enable, filter_linear_mipmap;
uniform float age = 0.0;

void fragment() {
	vec2 p = (UV-0.5)*7.6;
	vec2 noise = textureLod(waves, p*0.089-vec2(age*0.027,0.0),1.0).xy-0.5;
	float chaos = sin(9.1*p.x+age*2.4)*cos(7.1*p.y-age*1.7)+sin(14.6*p.y+age)*0.36;
	float r = length(p+noise*0.36)+0.055*chaos;
	float front = sqrt(age+0.015)*2.26;
	float d = front-r;
	float ridge = exp(-abs(d)*18.0)+0.62*exp(-abs(d-0.32)*14.0)+0.34*exp(-abs(d-0.58)*17.0);
	float trough = exp(-abs(d-0.115)*16.0)+0.57*exp(-abs(d-0.427)*14.0);
	float froth = (1.0-smoothstep(0.1,1.37,r+noise.y*1.75))*smoothstep(-0.05,0.2,d)*(1.0-smoothstep(0.53,1.75,age));
	float foam = ridge*clamp(0.4+noise.x*2.6+chaos*0.13,0.04,0.94)+froth*clamp(0.42+noise.y*2.6,0.05,0.83);
	ALBEDO = mix(vec3(0.012,0.046,0.054),vec3(0.47,0.63,0.59),smoothstep(0.0,0.5,foam));
	ALPHA = min(0.74,foam+0.62*trough)*(1.0-smoothstep(0.28,2.4,age));
}
