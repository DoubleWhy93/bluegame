shader_type spatial;
// Worn painted armour: any paint colour, with grime and rust patches taken from a scanned
// painted-metal texture set. Object-space triplanar, so it needs no UVs and doesn't swim on moving units.

uniform vec3 paint : source_color = vec3(0.36, 0.4, 0.28);
uniform sampler2D diff_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nor_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float scale = 1.6;
uniform float rust_amount = 1.0;

varying vec3 opos;
varying vec3 onrm;

void vertex() {
	opos = VERTEX * scale;
	onrm = NORMAL;
}

vec3 tri(sampler2D t, vec3 p, vec3 w) {
	return texture(t, p.zy).rgb * w.x + texture(t, p.xz).rgb * w.y + texture(t, p.xy).rgb * w.z;
}

void fragment() {
	vec3 w = pow(abs(onrm), vec3(4.0));
	w /= (w.x + w.y + w.z);
	vec3 d = tri(diff_tex, opos, w);
	vec3 arm = tri(arm_tex, opos, w);
	float lum = dot(d, vec3(0.3, 0.59, 0.11));
	// The source paint is green, so red-dominant texels are rust or bare metal.
	float rust = clamp((d.r - d.g) * 7.0 + 0.05, 0.0, 1.0) * rust_amount;
	vec3 col = paint * (0.3 + lum * 2.1);
	col = mix(col, d * vec3(1.0, 0.85, 0.75), rust);
	ALBEDO = col;
	AO = arm.r;
	ROUGHNESS = mix(arm.g, 0.75, rust);
	METALLIC = mix(0.25, 0.5, rust);
	NORMAL_MAP = tri(nor_tex, opos, w);
}
