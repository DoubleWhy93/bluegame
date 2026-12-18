shader_type canvas_item;

uniform sampler2D patina : repeat_enable, filter_linear_mipmap;
// The burn center and footprint radius are in local canvas pixels.
instance uniform vec4 damage = vec4(0.0);
instance uniform bool industrial = false;
varying vec2 local_pixel;

void vertex() {
	local_pixel = VERTEX;
}

void fragment() {
	if (industrial) {
		// Keep the finish anchored to the building even when its burn origin changes.
		vec2 uv = local_pixel / 186.0;
		float flecks = texture(patina, uv * 1.93).g;
		float runoff = texture(patina, uv * vec2(2.9, 0.46)).r;
		float stain = texture(patina, uv * 0.69 + 0.33).g;
		float neutral = 1.0 - smoothstep(0.10, 0.31, abs(COLOR.r - COLOR.b));
		float opaque = smoothstep(0.86, 1.0, COLOR.a);
		float dirt = smoothstep(0.48, 0.73, 0.35 * flecks + 0.65 * runoff);
		vec3 surface = COLOR.rgb * (0.74 + flecks * 0.33 + stain * 0.24);
		surface *= 1.0 - vec3(0.15, 0.23, 0.28) * dirt;
		COLOR.rgb = mix(COLOR.rgb, surface, neutral * opaque);
	}
	if (damage.w > 0.0) {
		vec2 p = (local_pixel - damage.xy) / max(damage.z, 1.0);
		float wear = damage.w;
		float grain = texture(patina, p * 0.91).g;
		float streak = texture(patina, p * vec2(1.9, 0.41) + 0.35).r;
		float edge = (grain - 0.48) * 0.41 + (streak - 0.48) * 0.24;
		float d = length(p * vec2(1.25, 0.85)) + edge;
		float soot = 1.0 - smoothstep(wear * 0.38, 0.43 + wear * 0.58, d);
		float heat = 1.0 - smoothstep(0.0, 0.39, d);
		float paint = smoothstep(0.10, 0.34, max(COLOR.b, COLOR.r) - COLOR.g);
		float mask = smoothstep(0.75, 0.98, COLOR.a) * (1.0 - 0.68 * paint);
		vec3 aged = COLOR.rgb * (1.0 - wear * (0.21 + 0.35 * (1.0 - grain)));
		vec3 carbon = vec3(0.056, 0.047, 0.042) + aged * (0.12 + grain * 0.36);
		aged = mix(aged, carbon, soot * min(1.0, wear * 1.7));
		aged += vec3(0.76, 0.15, 0.02) * heat * smoothstep(0.4, 0.94, wear) *
			smoothstep(0.48, 0.76, grain) * (0.85 + 0.15 * sin(TIME * 7.0 + p.x * 11.0));
		COLOR.rgb = mix(COLOR.rgb, aged, mask);
	}
}
