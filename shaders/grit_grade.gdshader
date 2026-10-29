shader_type canvas_item;
// Full-screen grade for the pre-rendered 2D look: washed-out, split-toned colour, film grain, vignette
// and optional chunky pixels, in the spirit of late-90s isometric RTS art.

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float saturation = 0.7;
uniform float contrast = 1.1;
uniform vec3 highlight_tint = vec3(1.07, 0.98, 0.84);
uniform vec3 shadow_tint = vec3(0.88, 0.97, 1.0);
uniform float grain = 0.07;
uniform float vignette = 0.85;
// Screen pixels per art pixel; 1 keeps full resolution.
uniform float pixel_size = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 px = floor(FRAGCOORD.xy / pixel_size) * pixel_size + pixel_size * 0.5;
	vec3 c = texture(screen_tex, px * SCREEN_PIXEL_SIZE).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, saturation);
	c = mix(c, c * highlight_tint, smoothstep(0.25, 0.85, l));
	c = mix(c, c * shadow_tint, 1.0 - smoothstep(0.0, 0.35, l));
	c = (c - 0.45) * contrast + 0.45;
	float n = hash(floor(FRAGCOORD.xy / pixel_size) + fract(TIME * 7.13) * vec2(91.7, 37.3));
	c += (n - 0.5) * grain;
	vec2 d = SCREEN_UV - 0.5;
	c *= 1.0 - dot(d, d) * vignette;
	COLOR = vec4(c, 1.0);
}
