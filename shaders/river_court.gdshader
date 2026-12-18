shader_type canvas_item;
render_mode unshaded;

uniform sampler2D concrete : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D earth : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
instance uniform float span = 12.0;
instance uniform float half_width = 3.65;
instance uniform float toe = 0.0;
instance uniform vec2 origin;
instance uniform bool owned = false;
instance uniform bool factory = false;

void fragment() {
	// The marks viewport is projected onto the terrain. Work in ground
	// metres so paving courses remain the same size at every zoom level.
	vec2 p = (UV-0.5)*span;
	vec2 g = vec2(p.x+p.y,p.y-p.x)*0.707107;
	vec2 w = g+origin;
	vec3 gravel = texture(earth,w*0.28).rgb;
	vec3 slab = texture(concrete,w*0.22).rgb;
	float grit = gravel.r - 0.18;
	float chips = texture(earth,w*0.96).r;
	float patch = texture(earth,w*0.085+0.24).r;
	// The large buildings sit on a shallower diagonal than the little depots.
	vec2 yard_axes = toe > 0.1 ? vec2(dot(p,vec2(0.76,0.65)),dot(p,vec2(-0.37,0.93))) : g;
	vec2 d = abs(yard_axes)-(toe > 0.1 ? half_width*vec2(1.08,0.96) : vec2(half_width*0.96));
	float edge = length(max(d,vec2(0.0))) + min(max(d.x,d.y),0.0);
	vec2 cell = yard_axes/vec2(0.49,0.29);
	cell.x += mod(floor(cell.y),2.0)*0.5;
	vec2 seam = 0.5-abs(fract(cell+grit*0.08)-0.5);
	float joint = min(seam.x*0.56,seam.y*0.32);
	float tone = fract(52.982*fract(dot(floor(cell),vec2(0.06711,0.00584))));
	// Broken perimeter stones and loose grit interrupt the straight border.
	float broken = smoothstep(0.72,0.96,tone)*smoothstep(-0.81,-0.19,edge);
	float blend = 1.0-smoothstep(-0.095,0.12,edge+grit*0.67+broken*0.34);
	float bevel = smoothstep(0.0,0.033,joint);
	vec3 stone = slab*vec3(1.5,1.35,1.12)*(0.73+0.47*tone)*(0.6+0.4*bevel);
	float trim = 1.0-smoothstep(0.068,0.091,abs(edge+0.14));
	float course = fract((d.x>d.y ? yard_axes.y : yard_axes.x)*1.55);
	stone = mix(stone,slab*vec3(1.84,1.52,1.14)*(0.52+0.48*smoothstep(0.0,0.08,course)),trim);
	vec3 soil = gravel*vec3(0.85,0.94,1.05)+vec3(0.055,0.038,0.021);
	float dirt = smoothstep(-0.77,0.14,edge+grit*1.6+tone*0.28);
	vec3 yard = mix(soil,stone,blend*(0.92-dirt*0.34));
	float vegetation = smoothstep(-1.21,0.32,edge+0.65*grit)*smoothstep(0.09,0.32,patch+chips*0.67);
	float moss = clamp(vegetation*(0.38+0.76*(1.0-bevel)+0.48*broken),0.0,0.88);
	yard = mix(yard,vec3(0.11,0.115,0.035)*(0.42+2.7*chips),moss);
	yard *= clamp(0.78+1.34*chips,0.63,1.17);
	if (factory) {
		// Paired tread impressions fan out from the workshop doors.
		float travel = p.y-0.4*p.x-1.34;
		float lateral = p.x+travel*0.59;
		float lane = min(abs(lateral+2.25+0.033*travel*travel),abs(lateral+0.21-0.048*travel*travel));
		float rubber = 1.0-smoothstep(0.058,0.216,abs(lane-0.46)+grit*0.23);
		float wear = smoothstep(-0.25,0.18,travel)*(1.0-smoothstep(1.61,3.14,travel+grit));
		float cleat = smoothstep(-0.48,0.55,cos(26.0*travel+lane*4.7+grit*2.3));
		float muck = rubber*wear*clamp(0.69-grit,0.13,0.93);
		yard = mix(yard,soil*0.38,muck*(0.64+0.36*cleat));
		yard *= 1.0-0.32*muck*cleat;
		// Recessed iron trench drains just outside each loading bay.
		float grate = (1.0-smoothstep(0.084,0.119,abs(travel-0.41)))*(1.0-smoothstep(0.71,0.74,lane));
		float slots = smoothstep(-0.52,0.29,cos(lateral*56.0));
		float lip = smoothstep(0.051,0.093,abs(travel-0.41));
		vec3 iron = mix(vec3(0.064,0.051,0.041),vec3(0.31,0.27,0.23),max(slots,lip));
		iron += vec3(0.14,0.11,0.07)*lip;
		yard = mix(yard,iron*(0.86+chips*1.34),grate);
	}
	// Follow the actual bottom corners of the illustrated facades.
	float x = p.x/half_width;
	float depth = min(0.59+(x-toe)*0.40,0.59-(x-toe)*1.16);
	if (toe > 0.1 && !factory) {
		// The entrance steps project past the masonry on the headquarters.
		depth += 0.18*(1.0-smoothstep(0.21,0.33,abs(x+0.41)));
	}
	if (toe < 0.1) depth = 0.78-0.73*abs(x);
	float contact = max(max(abs(p.x)-half_width,p.y-depth*half_width),-p.y-0.18*half_width);
	float shade = 1.0-smoothstep(-0.19,0.38,contact);
	yard *= 1.0-0.57*shade;
	float coverage = 1.0-smoothstep(-0.09,0.78,edge+grit*1.95+(patch-0.16)*1.62+0.21*broken);
	float base = owned ? 1.0-smoothstep(0.23,0.63,length(p+vec2((toe>0.1 ? 4.74 : 3.32),0.0))) : 0.0;
	yard *= 1.0-base*0.65;
	coverage = max(coverage,base);
	COLOR = vec4(yard,max(coverage,shade*0.88));
}
