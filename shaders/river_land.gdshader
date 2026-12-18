shader_type spatial;
uniform sampler2D fields : repeat_disable, filter_linear_mipmap;
uniform sampler2D flow : repeat_disable, filter_linear_mipmap;
uniform sampler2D lane : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D marks : repeat_disable, filter_linear;
uniform sampler2D meadow : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pasture : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D dirt : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grass_n : repeat_enable, filter_linear_mipmap;
uniform sampler2D soil_n : repeat_enable, filter_linear_mipmap;
uniform sampler2D mud_n : repeat_enable, filter_linear_mipmap;
uniform sampler2D stubble : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 extent;
varying vec2 ground;

void vertex(){
	ground = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
	vec4 masks = textureLod(fields,ground / extent,1.0);
	VERTEX.y -= 0.81 * smoothstep(0.18,0.79,masks.a);
	VERTEX.y += (1.0 - masks.r) * 0.065 * sin(ground.x*0.92) * cos(ground.y*1.2);
}
void fragment(){
	vec4 masks = texture(fields,ground/extent);
	vec2 uv = ground / 8.2;
	vec2 path_uv = ground / 8.4;
	vec3 turf = texture(meadow,uv).rgb;
	vec3 gravel = texture(dirt,path_uv).rgb;
	float variation = texture(meadow,ground/43.0).g;
	float field = smoothstep(0.19,0.84,masks.b + turf.r*0.45);
	float road = smoothstep(0.01,0.97,masks.r + (variation-0.19)*0.81);
	float row = smoothstep(-0.75,0.91,cos(ground.x*14.0+variation*2.3+turf.g*2.4));
	float green = clamp(turf.g*4.1+0.31,0.38,1.7);
	float macro = texture(meadow,ground/73.0).g;
	vec3 grass = mix(vec3(0.041,0.068,0.025),vec3(0.185,0.185,0.069),smoothstep(0.09,0.32,variation+macro*0.55)) * green;
	vec3 hay = texture(pasture,ground/7.8).rgb * vec3(0.71,1.04,1.39);
	grass = mix(grass,hay*green,0.72);
	vec3 soil = (gravel * vec3(0.53,0.69,0.91)+vec3(0.013,0.014,0.016))*(1.0-0.67*masks.g);
	vec3 straw = texture(stubble,ground/8.3).rgb;
	vec3 crops = mix(grass,straw * vec3(0.61,0.91,1.34) * (0.76+row*0.16+variation*0.8) * green,0.86);
	vec4 path = texture(flow,ground/extent);
	vec2 phase = path.gb*2.0-1.0;
	float along = atan(phase.y,phase.x+0.0001)/TAU;
	float across = path.r + (variation - 0.14)*0.12;
	// Explicit derivatives prevent filtering across the phase wrap.
	vec2 uv_lane = vec2(across,along);
	vec3 ruts = textureGrad(lane,uv_lane,dFdx(ground)/4.6,dFdy(ground)/4.6).rgb;
	float strength = path.a*smoothstep(0.36,0.96,length(phase));
	// The road mask also includes the unpaved margins of the village yards.
	// Keep their loose aggregate visible under shadows cast across the yards.
	vec3 aggregate = mix(vec3(0.091,0.062,0.041),vec3(0.22,0.15,0.098),
		smoothstep(0.028,0.19,gravel.r+0.21*turf.g));
	soil = mix(soil,aggregate,(1.0-path.a)*0.68);
	// Keep the paired grooves readable when the lane texture drops a mip.
	// The baked distance is continuous through forks, unlike the lane UVs.
	float wear = 0.5 + 0.24*sin(ground.x*0.64 + ground.y*0.78 + variation*4.0)
		+ 0.26*sin(ground.y*1.19-ground.x*0.42 + macro*5.0);
	float groove = masks.g * strength * (0.63 + 0.47*wear);
	float hollows = texture(dirt,ground*0.046).r;
	float waterline = groove + 0.78*(hollows-0.10) + 0.57*(gravel.g-0.1);
	float puddle = smoothstep(0.73,0.94,waterline) * smoothstep(0.033,0.145,hollows);
	float wet = max(puddle,smoothstep(-0.019,0.054,ruts.b-ruts.r)*strength);
	soil = mix(soil,ruts * vec3(0.78,0.94,1.22),strength);
	// Uneven grass down the crown, worn through in frequently churned sections.
	float crown = (1.0-smoothstep(0.034,0.121,abs(across-0.5))) * strength;
	float shoots = smoothstep(0.055,0.21,variation*0.75+macro*0.42+turf.g*0.53-0.15*wear);
	soil = mix(soil,grass*vec3(0.74,1.04,0.74),crown*shoots*0.96);
	float shoulder = smoothstep(0.27,0.39,abs(across-0.5))*strength;
	soil = mix(soil,grass,shoulder*shoots*0.47);
	float lip = dot(vec2(dFdx(groove),dFdy(groove)),vec2(0.64,0.77));
	float relief = lip / max(0.002,length(dFdy(ground)));
	soil *= clamp(1.0-0.54*groove+0.18*relief,0.32,1.53);
	soil = mix(soil,vec3(0.037,0.042,0.047),puddle*0.78);
	vec3 land = mix(mix(grass,crops,field),soil,road);
	float bank = smoothstep(0.04,0.39,masks.a + gravel.g*0.15);
	ALBEDO = mix(land,soil*0.42,bank) * clamp(0.65+macro*2.1,0.68,1.12);
	vec4 decal = texture(marks,SCREEN_UV);
	ALBEDO = ALBEDO*(1.0-decal.a) + decal.rgb*decal.rgb;
	vec3 mud = texture(mud_n,path_uv).rgb;
	wet *= 1.0-decal.a;
	ALBEDO += vec3(0.104,0.143,0.198)*wet*(0.73+variation*1.5);
	SPECULAR = mix(0.19,0.48,wet);
	NORMAL_MAP = mix(mix(texture(grass_n,uv).rgb,texture(soil_n,path_uv).rgb,bank),mud,road);
	NORMAL_MAP_DEPTH = mix(0.91-road*0.54,0.06,wet);
	ROUGHNESS = mix(0.94 - bank*0.26 - road*0.24,0.12,wet);
}
