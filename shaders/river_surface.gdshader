shader_type spatial;
render_mode cull_disabled;

uniform sampler2D patina : repeat_enable, filter_linear_mipmap;
uniform sampler2D plaster : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D orchard : source_color, repeat_disable, filter_linear_mipmap;
instance uniform bool cottage = false;
instance uniform vec4 paint : source_color = vec4(0.57,0.51,0.39,1.0);
instance uniform float damage = 0.0;
instance uniform float wreck_heat = 0.0;
instance uniform vec2 bore = vec2(0.0);
instance uniform float leaf = 0.0;
instance uniform bool rock = false;
instance uniform bool vehicle = false;
instance uniform vec2 wear_offset = vec2(0.0);
// Local-space anchors plus remaining glow. A zero height means no mark.
instance uniform vec4 scar_a = vec4(0.0);
instance uniform vec4 scar_b = vec4(0.0);
instance uniform vec4 glint = vec4(0.0);
// Left and right travel in unscaled model units, plus the wheel radius.
instance uniform vec3 travel = vec3(0.0);
instance uniform vec2 track_soil = vec2(0.0);
instance uniform vec3 suspension = vec3(0.0);
// Wheel height, straight belt length, bend radius and local Z offset.
instance uniform vec4 running = vec4(0.0,1.816,0.207,0.0);
varying vec3 local;

mat2 spin(float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return mat2(vec2(c,s),vec2(-s,c));
}

// Return the YZ centre and angle along the closed path used by belt_links().
vec3 link_pose(float distance) {
	float run = running.y;
	float bend = running.z;
	float half_loop = run + PI*bend;
	float d = mod(distance,half_loop);
	float turn = max(0.0,d-run)/bend;
	vec2 yz = vec2(-bend*cos(turn),min(d,run)-0.5*run+bend*sin(turn));
	if (mod(distance,2.0*half_loop) >= half_loop) {
		yz = -yz;
		turn += PI;
	}
	return vec3(yz + vec2(bend+0.021,-running.w),-turn);
}

void vertex() {
	local = VERTEX;
	if (cottage && damage>0.0) {
		// Warp the exposed masonry as a continuous surface so neighbouring
		// courses still meet along their shared edges.
		float strain = smoothstep(0.1,1.2,local.y);
		VERTEX += strain*vec3(0.032,0.055,0.039)*sin(local.yzx*7.1+local.zxy*4.3);
	}
	if (travel.z>0.0 && UV.x<=0.01) {
		// Tilt only the sprung armour. Tagged running gear stays planted.
		vec3 arm = VERTEX-vec3(0.0,0.22,0.0);
		vec3 shift = cross(suspension,arm);
		VERTEX += shift+0.5*cross(suspension,shift);
		NORMAL = normalize(NORMAL+cross(suspension,NORMAL));
	}
	if (travel.z > 0.0 && UV.x > 0.01) {
		float distance = VERTEX.x < 0.0 ? travel.x : travel.y;
		if (UV.x < 0.5) {
			vec2 centre = vec2(running.x > 0.0 ? running.x : travel.z+0.018,(UV.x-0.25)*5.0);
			mat2 roll = spin(-distance/travel.z);
			VERTEX.yz = centre + roll * (VERTEX.yz-centre);
			NORMAL.yz = roll * NORMAL.yz;
		} else {
			float start = (UV.x-0.5)*4.0*(running.y+PI*running.z);
			vec3 rest = link_pose(start);
			vec3 moved = link_pose(start+distance);
			mat2 roll = spin(moved.z-rest.z);
			VERTEX.yz = moved.xy + roll * (VERTEX.yz-rest.xy);
			NORMAL.yz = roll * NORMAL.yz;
		}
	}
	if (leaf > 0.0 && damage == 0.0 && VERTEX.y > 0.45) {
		float wave = dot(MODEL_MATRIX[3].xz,vec2(0.21,0.57)) + TIME * 1.4;
		VERTEX.x += (sin(wave + local.z) + 0.3*sin(2.3*wave + local.x*3.0)) * 0.004 * local.y * local.y;
	}
}

vec3 ember(vec4 mark, float fleck, inout vec3 base) {
	float radius = length((local - mark.xyz) * vec3(1.0,0.68,1.0));
	float d = radius + (fleck-0.5)*0.14;
	float soot = 1.0 - smoothstep(0.11,0.245,d);
	float core = 1.0 - smoothstep(0.034,0.091,d);
	float lip = 1.0 - smoothstep(0.002,0.019,abs(d-0.078));
	base = mix(base,vec3(0.021,0.012,0.009) + lip*vec3(0.19,0.107,0.052),soot);
	float heat = mark.w;
	return heat * (vec3(3.7,0.7*heat,0.052)*(core+lip*0.43)
		+ vec3(1.32,0.21,0.021)*soot*heat + vec3(1.5,1.16,0.49)*core*pow(heat,6.0));
}

void fragment() {
	vec2 uv = vec2(local.x - 0.73*local.z, local.y + 0.43*local.z + 0.24*local.x);
	if (vehicle) {
		// Choose one projection per face in the rest pose. In particular the
		// raked rear panels run almost parallel to the scenery projection.
		vec3 axis = abs(cross(dFdx(local),dFdy(local)));
		if (axis.y > max(axis.x,axis.z)) uv = local.xz;
		else if (axis.x > axis.z) uv = local.zy;
		else uv = local.xy;
		uv += wear_offset;
	}
	float dust = texture(patina,uv * 0.47).g;
	float marks = texture(patina,uv * vec2(1.47,0.27)).r;
	vec3 tint = COLOR.rgb;
	bool band = tint.r > 0.94 && tint.b > 0.94 && tint.g < 0.03;
	bool lit = tint.r > 0.94 && tint.g > 0.46 && tint.b < 0.01;
	if (band) tint = paint.rgb;
	if (vehicle && band) {
		float chip = texture(patina,uv*1.87).g;
		tint = mix(tint,vec3(0.16,0.125,0.073),0.12 + smoothstep(0.57,0.67,chip)*0.67);
	}
	float grain = clamp(0.08 + 0.86*dust + 0.45*marks,0.33,1.16);
	float polish = 0.0;
	float mud = 0.0;
	float metal = 0.0;
	float textile = 0.0;
	float rubber = 0.0;
	float glass = 0.0;
	if (vehicle && !band && !lit) {
		float grit = texture(patina,uv*2.16).g;
		float mottling = texture(plaster,uv*0.78).r;
		if (COLOR.a < 0.55) {
			// Worn through to primer on exposed ridges. Mask baked in patinate().
			float panel = texture(patina,uv*0.32 + vec2(0.3,0.6)).g;
			float patch = smoothstep(0.48,0.53,panel + (grit-0.5)*0.14);
			tint *= mix(vec3(0.52,0.57,0.54),vec3(1.33,1.24,1.08),patch);
			float chips = smoothstep(0.57,0.65,grit);
			polish = (1.0-smoothstep(0.0,0.46,COLOR.a))*smoothstep(0.32,0.56,grit);
			tint = mix(tint,vec3(0.069,0.041,0.027),chips*0.81);
			tint = mix(tint,vec3(0.39,0.323,0.245),polish*0.73);
		} else if (COLOR.a < 0.66) {
			metal = 1.0;
		} else if (COLOR.a < 0.76) {
			rubber = 1.0;
		} else if (COLOR.a < 0.86) {
			textile = 1.0;
		} else if (COLOR.a < 0.96) {
			glass = 1.0;
		}
		float surface_detail = 1.0-max(glass,max(textile*0.62,rubber*0.54));
		tint *= mix(1.0,clamp(0.46 + mottling*2.4,0.48,1.54),surface_detail);
		mud = travel.z > 0.0 ? 1.0-smoothstep(0.08,0.58,local.y+(grit-0.5)*0.84) : 0.0;
		tint = mix(tint,vec3(0.18,0.106,0.052),mud*(0.53-rubber*0.23));
		grain *= mix(1.0,clamp(grit*2.35,0.52,1.38),surface_detail);
	}
	if (cottage) {
		vec3 wall = texture(plaster,uv * 0.38).rgb;
		grain *= clamp(0.39 + wall.r*2.6,0.38,1.18);
		float stain = 1.0 - smoothstep(0.04,0.47,local.y + (marks-0.5)*0.65);
		tint = mix(tint,vec3(0.136,0.071,0.033),stain*0.72);
		// Deep soot in the exposed rooms, pale fractured edges along the breach.
		float broken = texture(patina,uv*1.73).g;
		float cavity = 1.0-smoothstep(0.64,0.91,max(abs(local.x)*0.5,abs(local.z)));
		float scorch = 1.0-smoothstep(0.18,1.38,abs(local.x-0.21)+(dust-0.48)*1.21);
		tint *= mix(vec3(1.0),vec3(0.23,0.18,0.14),scorch*0.78);
		tint *= clamp(0.49+broken*1.15+wall.r*0.21,0.53,1.25)*(1.0-0.52*cavity);
		if (damage>0.0) {
			float ash = texture(patina,uv*0.67+vec2(0.13,0.74)).r;
			float chip = smoothstep(0.38,0.72,ash*0.58+broken*0.56);
			tint *= mix(vec3(0.35,0.29,0.25),vec3(1.02,0.91,0.84),chip);
			tint *= mix(0.54,1.0,smoothstep(0.05,0.78,local.y));
		}
	}
	float burn = smoothstep(0.13,0.92,damage + (dust - 0.48) * damage * 0.93);
	float ao = mix(0.58,1.0,smoothstep(-0.04,0.46,local.y));
	ALBEDO = mix(tint * grain * ao,vec3(0.032,0.024,0.020)*grain,burn);
	ROUGHNESS = 0.69 + 0.22*marks - polish*0.31*(1.0-burn);
	if (vehicle) {
		// A low-frequency reflection of the sky and field keeps curved trim
		// readable under the orthographic camera and flat ambient light.
		vec3 reflected = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
		float sky = smoothstep(-0.15,0.32,reflected.y);
		vec3 ambient = mix(vec3(0.071,0.049,0.028),vec3(0.27,0.36,0.46),sky);
		float rim = pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),3.0);
		float clean = (1.0-burn)*(1.0-0.8*mud);
		// Break up broad highlights where oxide and dust dull the finish.
		float tarnish = metal*smoothstep(0.38,0.63,0.6*dust+0.4*marks);
		clean *= 1.0-0.7*tarnish;
		float exposed = max(metal,polish);
		METALLIC = exposed*clean*0.54;
		ROUGHNESS = mix(ROUGHNESS,0.41+0.18*marks,exposed*clean);
		ROUGHNESS = mix(ROUGHNESS,0.93,max(rubber,textile));
		ROUGHNESS = mix(ROUGHNESS,0.18,glass*clean);
		SPECULAR = 0.42-0.28*textile-0.17*rubber;
		EMISSION = ambient*clean*(glass*(0.48+rim)+exposed*(0.074+rim*0.32));
		ALBEDO += vec3(0.27,0.20,0.124)*rim*textile*(1.0-burn);
		float soil = local.x<0.0 ? track_soil.x : track_soil.y;
		if (soil>0.01) {
			float flecks = texture(patina,uv*vec2(3.4,2.7)).g;
			float height = local.y+1.08*(flecks-0.49)+0.67*(dust-0.49);
			float crust = soil*(1.0-smoothstep(0.09,0.62,height))*(1.0-burn);
			ALBEDO = mix(ALBEDO,vec3(0.092,0.039,0.013)*grain*ao,crust*0.93);
			ROUGHNESS = mix(ROUGHNESS,0.27+0.24*flecks,crust);
			METALLIC *= 1.0-crust;
		}
	}
	if (rock) {
		vec3 minerals = texture(patina,uv*0.61).rgb;
		ALBEDO = vec3(0.16,0.15,0.145) * ao * grain * (0.21 + minerals.g*1.55);
	}
	if (leaf > 0.0) {
		// The radial branch mesh has one bark colour. Leaves keep their
		// individual brightness, with warm skylight on the underside.
		bool bark = distance(COLOR.rgb,vec3(0.102,0.054,0.027))<0.012;
		float exposed = smoothstep(0.52,2.89,local.y);
		if (bark) {
			float stripe = texture(patina,vec2(local.x+local.z,local.y)*vec2(2.3,0.28)).r;
			vec2 bark_uv = vec2(310.0+155.0*(local.x+local.z),1119.0-local.y*33.0);
			vec3 wood = textureLod(orchard,bark_uv/vec2(textureSize(orchard,0)),0.85).rgb;
			ALBEDO = mix(vec3(0.059,0.029,0.013),vec3(0.245,0.14,0.059),stripe)*0.46+wood;
			EMISSION = ALBEDO*0.15;
		} else {
			float mottling = texture(patina,uv*1.41).r;
			float variation = clamp(length(COLOR.rgb)*1.65+0.28,0.38,1.08);
			vec3 leaves = mix(vec3(0.147,0.174,0.036),vec3(0.48,0.197,0.021),smoothstep(0.27,0.87,leaf));
			// Project the matching atlas crown onto the moving branches. Fold
			// at the edges of the interior patch to avoid sampling the trunk.
			vec3 axis = abs(cross(dFdx(local),dFdy(local)));
			vec2 plane = axis.x>axis.z ? local.zy : local.xy;
			if (axis.y>max(axis.x,axis.z)) plane = local.xz;
			vec2 patch_uv = abs(fract(plane*0.32+0.5)-0.5)*vec2(503.0,405.0);
			vec2 origin = vec2(181.0+step(0.5,leaf)*661.0,743.0);
			vec3 detail = textureLod(orchard,(origin+patch_uv)/vec2(textureSize(orchard,0)),0.64).rgb;
			ALBEDO = (leaves*0.44+detail*0.74)*variation*(0.48+1.06*mottling)*(0.72+0.38*exposed);
			BACKLIGHT = ALBEDO*0.45;
			EMISSION = ALBEDO*0.14;
		}
	}
	if (lit) EMISSION = vec3(2.9,1.48,0.35) * (1.0-burn);
	if (vehicle && COLOR.r < 0.01 && COLOR.g > 0.95 && COLOR.b > 0.95) {
		EMISSION = vec3(0.25,1.34,2.6)*(1.0-burn)*(0.93+0.13*sin(TIME*6.0));
	}
	if (band) EMISSION = tint * 0.18 * (1.0-burn);
	if (vehicle && (scar_a.y > 0.0 || glint.y > 0.0)) {
		vec3 glow = vec3(0.0);
		if (glint.y > 0.0) {
			// A glancing strike strips paint. Leave a narrow, tapered groove
			// across the struck face after its brief blue flash goes out.
			vec3 delta = local - glint.xyz;
			vec2 radial = normalize(glint.xz+vec2(0.0001,0.0));
			float along = dot(delta.xz,radial);
			float across = dot(delta.xz,vec2(-radial.y,radial.x));
			float cut = across + 0.27*along + 0.32*delta.y + (dust-0.5)*0.038;
			float falloff = 1.0-smoothstep(0.085,0.32,length(delta));
			float width = (0.008+0.024*falloff)*(0.61+marks);
			float aa = clamp(fwidth(cut),0.003,0.03);
			float scrape = (1.0-smoothstep(width-aa,width+aa,abs(cut)))*falloff;
			float lip = smoothstep(-0.006,0.012,cut);
			vec3 steel = mix(vec3(0.026,0.019,0.014),vec3(0.53,0.49,0.42),lip);
			ALBEDO = mix(ALBEDO,steel*grain,scrape*(1.0-burn));
			ROUGHNESS = mix(ROUGHNESS,0.32,scrape*lip);
			float flash = glint.w*glint.w;
			glow += vec3(0.49,0.82,1.0)*flash*(scrape*2.3+falloff*0.22);
			glow += vec3(0.11,0.12,0.13)*scrape*lip;
		}
		if (scar_a.y > 0.0) glow += ember(scar_a,dust,ALBEDO);
		if (scar_b.y > 0.0) glow += ember(scar_b,marks,ALBEDO);
		EMISSION += glow*(1.0-burn);
	}
	if (bore.x < 0.0) {
		float depth = local.z-bore.x;
		float lip = 1.0-smoothstep(0.014,0.17,depth);
		float inside = 1.0-smoothstep(0.042,0.075,length(local.xy));
		ALBEDO *= 1.0-lip*(0.26+0.51*inside);
		EMISSION += vec3(1.0,0.19*bore.y,0.018)*lip*bore.y*(0.28+2.1*inside);
	}
	if (vehicle && damage > 1.0) {
		// Cool, powdery ash on exposed surfaces, with the last heat visible in seams.
		float crust = texture(patina,uv*vec2(2.77,3.46)).g;
		float scale = smoothstep(0.44,0.68,0.31*marks+0.46*crust+0.23*dust);
		float recess = 1.0-smoothstep(0.04,0.24,dot(tint,vec3(0.3,0.59,0.11)));
		float edge = pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),3.0);
		float heat = wreck_heat*wreck_heat;
		float char = (0.48+0.52*ao)*(1.0-recess*0.58);
		ALBEDO = mix(vec3(0.014,0.012,0.011),vec3(0.114,0.099,0.086),scale)*char;
		ALBEDO += vec3(0.075,0.064,0.056)*edge*grain;
		float radius = length(local.xz*vec2(0.87,0.77));
		float focus = 1.0-smoothstep(0.24,0.94,radius+0.36*(dust-0.5));
		float patches = smoothstep(0.55,0.69,crust*0.66+marks*0.34);
		float cracks = 1.0-smoothstep(0.005,0.024,abs(crust-0.55));
		float coal = patches*(0.05+0.23*recess+0.21*edge)+cracks*(0.11+0.49*recess);
		EMISSION = vec3(1.0,0.105*heat,0.009)*heat*coal*ao*focus*(1.0-rubber);
		ROUGHNESS = 0.96;
	}
}
