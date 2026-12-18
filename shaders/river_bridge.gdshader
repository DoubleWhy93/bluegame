shader_type spatial;

uniform sampler2D patina : repeat_enable, filter_linear_mipmap;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
uniform sampler2D mud : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D marks : repeat_disable, filter_linear;
uniform vec4 span = vec4(0.0);
varying vec3 p;
varying vec4 finish;
varying vec3 face;

void vertex(){
	p = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	finish = INSTANCE_CUSTOM;
	face = NORMAL;
}

void fragment(){
	vec2 uv = p.xz + p.y * vec2(0.07,0.62);
	vec3 wood = texture(grain,uv*vec2(0.24,2.75)).rgb;
	float damp = texture(patina,uv*0.65).g;
	float splash = 1.0-smoothstep(-0.16,0.26,p.y+0.24*(damp-0.5));
	float polish = smoothstep(0.06,0.11,p.y);
	ALBEDO = COLOR.rgb * clamp(0.21+wood.g*0.93+damp*0.52,0.38,1.38);
	ALBEDO *= mix(0.7+0.45*damp,1.0,polish);
	ALBEDO *= 1.0-0.54*splash;
	ROUGHNESS = 0.78+0.16*wood.r-0.19*splash;
	SPECULAR = 0.19;
	if (span.z==0.0) {
		// Saw cuts and nail heads stay on the boards as they topple.
		bool post = finish.y>0.5;
		vec2 board = post ? UV.yx*vec2(0.87,0.138) : UV*vec2(1.99,0.115);
		vec2 fibre = board+finish.z*3.0;
		fibre.y += 0.008*sin(11.0*fibre.x);
		float split = texture(patina,fibre*vec2(0.12,2.7)).g;
		float streak = texture(grain,fibre*vec2(0.16,2.15)).g;
		vec2 edge = min(UV,1.0-UV);
		float rim = 1.0-smoothstep(0.0,0.14,post ? edge.x : edge.y);
		float end = 1.0-smoothstep(0.0,0.06,post ? edge.y : edge.x);
		vec3 oak = mix(COLOR.rgb,vec3(0.21,0.17,0.12),smoothstep(0.33,0.62,damp)*0.48);
		ALBEDO = oak*clamp(3.25*streak+2.2*split-2.12,0.19,1.31);
		ALBEDO += vec3(0.061,0.049,0.033)*rim;
		ALBEDO *= (1.0-0.51*end)*(1.0-0.67*splash);
		if (!post && abs(face.z)>0.5) {
			float nail = length(vec2(edge.x*1.99-0.032,board.y-0.057));
			ALBEDO *= 0.19+0.81*smoothstep(0.009,0.024,nail);
		}
	} else {
		vec2 local = p.xz-span.xy;
		float seed = finish.z;
		vec2 surface = abs(face.y)>0.5 ? p.xz : vec2(p.x+p.z,p.y);
		vec2 edge = min(UV,1.0-UV);
		float border = 1.0-smoothstep(0.0,0.043,min(edge.x,edge.y));
		vec3 stains = texture(patina,surface*0.42+seed).rgb;
		float rust = smoothstep(0.19,0.54,stains.r-stains.g*0.64);
		float fleck = texture(grain,surface*1.2).g;
		if (finish.x>1.5) {
			// Broken sandstone courses, dark mortar and moss at the foot.
			float chips = texture(grain,surface*0.53+seed).g;
			float pores = texture(patina,surface*1.36+seed).g;
			float wash = texture(wear,surface*0.47+seed).g;
			float moss = 1.0-smoothstep(0.1,0.51,p.y+0.88*(stains.g-0.42));
			float lichen = smoothstep(0.59,0.81,pores*0.49+(1.0-wash)*0.53+border*0.16);
			ALBEDO = COLOR.rgb*clamp(2.3*chips+1.1*fleck+1.1*pores+2.36*wash-2.54,0.28,1.24);
			ALBEDO *= mix(vec3(1.0),vec3(0.34,0.47,0.21),max(moss*0.92,lichen*0.76));
			ALBEDO *= 1.0-0.66*border;
			ROUGHNESS = 0.94;
		} else if (finish.x>0.5) {
			ALBEDO = mix(COLOR.rgb*0.59,vec3(0.216,0.068,0.021),rust)*(.36+fleck);
			ALBEDO += border*vec3(0.064,0.056,0.045);
			METALLIC = 0.54*(1.0-rust);
			ROUGHNESS = mix(0.44,0.93,rust);
		} else {
			vec2 along = finish.y<0.5 ? p.xz : (finish.y>1.5 ? vec2(p.z,p.x+p.y) : vec2(p.y,p.x+p.z));
			along.y += seed*4.7+0.008*sin(along.x*6.5+seed*30.0);
			float fibres = texture(grain,along*vec2(0.087,1.4)).g;
			float splits = texture(patina,along*vec2(0.116,2.2)).g;
			float faded = smoothstep(0.31,0.62,stains.g+fleck*0.13);
			vec3 oak = mix(COLOR.rgb,vec3(0.189,0.166,0.135),faded*0.44);
			float veins = textureLod(patina,along*vec2(0.15,1.32),1.5).r;
			ALBEDO = oak*clamp(fibres*2.4+splits*1.3+veins*0.9-1.67,0.25,1.46);
			ALBEDO *= 1.0-0.32*border-0.49*splash;
			if (finish.w>0.5 && face.y>0.5) {
				// Warp the grain around knots and leave a pale edge on split boards.
				vec2 plank = finish.y<0.5 ? local.xy : local.yx;
				vec2 knot = vec2(plank.x-(seed-0.5)*3.6,(UV.y-0.5)*0.31);
				if (finish.y>1.5) knot.y = (UV.x-0.5)*0.254;
				float radius = length(knot*vec2(0.51,1.0));
				float bow = 0.049*exp(-radius*12.0)*sin(knot.y*37.0);
				vec2 growth = vec2(plank.x,plank.y+bow+0.007*sin(plank.x*5.1+seed*19.0));
				float rings = texture(wear,growth*vec2(0.11,1.31)+seed).r;
				float cut = texture(grain,growth*vec2(0.29,2.57)+seed).g;
				float eye = 1.0-smoothstep(0.018,0.063,radius);
				ALBEDO *= clamp(2.6*rings+2.8*cut-1.61,0.42,1.36)*(1.0-eye*0.66);
				ALBEDO *= mix(0.78,1.23,seed);
				ALBEDO += vec3(0.062,0.045,0.022)*border*smoothstep(0.43,0.57,cut);
				vec3 dirt = texture(mud,local*vec2(0.24,0.13)).rgb;
				float smear = texture(mud,local*vec2(0.42,0.29)+0.36).r;
				float approach = smoothstep(0.66,1.12,abs(local.y)/span.w+smear*1.5-0.1);
				float lane = abs(abs(local.x)-0.84+0.064*sin(local.y*1.9));
				float rut = 1.0-smoothstep(0.085,0.41,lane+0.12*(stains.g-0.5));
				float verge = smoothstep(span.z-0.77,span.z-0.1,abs(local.x));
				float grit = clamp((approach+rut*0.62+verge)*(.93+stains.g-fleck*0.66),0.0,0.86);
				ALBEDO = mix(ALBEDO,dirt*vec3(0.54,0.64,0.66),grit);
				float cleat = smoothstep(0.34,0.87,cos(local.y*28.0+3.1*lane+smear*2.7));
				ALBEDO *= 1.0-0.36*rut*cleat*smoothstep(0.04,0.18,smear);
				ALBEDO *= 1.0-0.39*verge;
				ROUGHNESS = 0.82-0.34*rut;
				vec4 decal = texture(marks,SCREEN_UV);
				ALBEDO = ALBEDO*(1.0-decal.a)+decal.rgb*decal.rgb;
			}
		}
	}
}
