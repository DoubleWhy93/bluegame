shader_type canvas_item;

uniform sampler2D patina : repeat_enable, filter_linear_mipmap;
// Negative values leave live vehicles untouched, zero is cold ash.
instance uniform float wreck_heat = -1.0;
// Projected forward vector, deck height in sprite pixels and fraction of paint lost.
instance uniform vec4 damage_pose = vec4(0.0);
instance uniform float body_radius = 0.0;
varying vec2 local_pixel;

void vertex() {
	local_pixel = VERTEX;
}

void fragment() {
	// Feather only the translucent baked shadow on the battle vehicle sheets.
	if (body_radius > 0.0) {
		float distance_from_base = length(local_pixel * vec2(1.0, 1.65)) / body_radius;
		float fade = smoothstep(0.42, 0.96, distance_from_base);
		COLOR.a *= 1.0 - fade * (1.0 - smoothstep(0.72, 0.98, COLOR.a));
	}
	// Keep the grain attached to the vehicle as it moves between sheet frames.
	vec3 wear = texture(patina, local_pixel / 138.0).rgb;
	vec3 base = texture(TEXTURE, UV).rgb;
	vec2 step_uv = TEXTURE_PIXEL_SIZE * 1.2;
	vec3 above = texture(TEXTURE, UV - step_uv).rgb;
	vec3 below = texture(TEXTURE, UV + step_uv).rgb;
	vec3 edge = clamp(base - (above + below) * 0.5, vec3(-0.10), vec3(0.10));
	float metal = 1.0 - smoothstep(0.12, 0.38, max(base.r, base.b) - min(base.g, base.b));
	float dust = smoothstep(-22.0, 9.0, local_pixel.y) * 0.23;
	vec3 finish = COLOR.rgb * (1.0 + (wear.g - 0.43) * 0.24 * metal);
	finish += edge * 0.32 * COLOR.a;
	COLOR.rgb = mix(finish, finish * vec3(1.12, 0.96, 0.76), dust);
	if (damage_pose.w > 0.0 && wreck_heat < 0.0) {
		// Unproject onto the deck and rotate into the current sheet frame's coordinates.
		vec2 deck = (local_pixel + vec2(0.0, damage_pose.z)) * vec2(1.0, 2.0);
		vec2 forward = damage_pose.xy;
		vec2 uv = vec2(dot(deck, vec2(-forward.y, forward.x)), dot(deck, forward));
		float loss = pow(damage_pose.w, 0.72);
		float grain = texture(patina, uv / 91.0 + vec2(0.42, 0.67), 0.4).g;
		float stain = texture(patina, uv / 187.0 + vec2(0.3, 0.2)).r;
		float rear = length((uv - vec2(-9.0, -39.0)) * vec2(0.83, 1.04));
		float side = length((uv - vec2(32.0, 24.0)) * vec2(1.23, 0.82));
		float dist = min(rear, side + 9.0) + (grain - 0.5) * 35.0 + (stain - 0.5) * 26.0;
		float scar = 1.0 - smoothstep(19.0 * loss, 25.0 * loss + 17.0, dist);
		float chip = smoothstep(0.67, 0.9, grain + 0.15 * stain) * (1.0 - scar);
		float marking = smoothstep(0.17, 0.44, base.r - base.b);
		float strength = loss * (1.0 - 0.7 * marking) * smoothstep(0.75, 0.98, COLOR.a);
		vec3 scraped = mix(COLOR.rgb, vec3(0.52, 0.49, 0.43) + edge, chip * strength);
		scraped *= 1.0 - strength * (0.12 + 0.26 * (1.0 - grain));
		vec3 charred = vec3(0.055, 0.047, 0.039) + base * (0.14 + 0.27 * grain) + max(edge, vec3(0.0));
		COLOR.rgb = mix(scraped, charred, scar * min(1.0, strength * 1.35));
	}
	if (wreck_heat >= 0.0) {
		float grain = texture(patina, local_pixel / 104.0, 0.85).g;
		float flakes = smoothstep(0.26, 0.79, grain * 0.65 + wear.g * 0.35);
		float value = dot(base, vec3(0.28, 0.59, 0.13));
		vec3 soot = mix(vec3(0.19, 0.18, 0.17), vec3(0.54, 0.51, 0.48), flakes);
		vec3 ash = value * soot + max(edge, vec3(0.0)) * 0.43;
		float center = 1.0 - smoothstep(8.0, 56.0, length(local_pixel + vec2(0.0, 32.0)));
		float flicker = 0.88 + 0.12 * sin(TIME * 9.0 + local_pixel.x * 0.13);
		float heat = smoothstep(0.53, 0.82, grain * 0.7 + wear.g * 0.3) * center * wreck_heat;
		COLOR.rgb = ash + vec3(0.52, 0.092, 0.016) * heat * flicker;
	}
}
