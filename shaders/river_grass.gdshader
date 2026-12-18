shader_type spatial;
render_mode cull_disabled, world_vertex_coords;

// The imported tuft has a single triangle per blade. Bend only its tip,
// in world space so neighbouring clusters share a gust across tile borders.
void vertex() {
	vec2 root = MODEL_MATRIX[3].xz;
	float height = max(0.0,VERTEX.y-MODEL_MATRIX[3].y);
	float tip = smoothstep(0.02,0.24,height);
	float phase = dot(root,vec2(0.84,-0.49));
	float ripple = sin(dot(VERTEX.xz,vec2(5.1,3.8))-TIME*3.2);
	float gust = sin(phase-TIME*1.36)+0.52*sin(phase*2.41-TIME*2.0);
	VERTEX.xz += vec2(0.91,-0.37)*height*(0.14+0.16*gust+0.07*ripple);
	float dry = smoothstep(-0.63,1.23,sin(phase*0.71)+cos(root.y*1.68+root.x*0.44));
	vec3 straw = vec3(0.53,0.32,0.081);
	vec3 base = mix(COLOR.rgb,straw,0.47*dry);
	COLOR.rgb = mix(base*0.36,base*1.32+vec3(0.062,0.045,0.012),tip);
	// Approximate the light gathered by a cluster of thin translucent blades.
	NORMAL = normalize(vec3(NORMAL.x*0.44,1.0,NORMAL.z*0.44));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.98;
	SPECULAR = 0.07;
}
