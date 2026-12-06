// The Nile: murky green-brown water, two layers of low-res ripple noise drifting downstream
// (north, -Z) at different speeds, the crests catching the light; a glossy sun glint. Kept
// chunky (nearest filtering) for the PS2 look.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec3 deep : source_color = vec3(0.17, 0.3, 0.27);
uniform vec3 crest : source_color = vec3(0.42, 0.55, 0.48);
uniform sampler2D ripples : filter_nearest, repeat_enable;

varying vec3 w_pos;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = w_pos.xz;
	float a = texture(ripples, p * 0.018 + vec2(0.0, TIME * 0.012)).r;
	float b = texture(ripples, p * 0.041 + vec2(TIME * 0.006, TIME * 0.025)).r;
	float m = smoothstep(0.62, 0.9, a * 0.6 + b * 0.55);
	ALBEDO = mix(deep, crest, m);
	ROUGHNESS = 0.18 + 0.3 * m;
	SPECULAR = 0.6;
	NORMAL = normalize(mix(NORMAL, NORMAL + vec3(a - 0.5, 0.0, b - 0.5) * 0.4, 0.5));
}
