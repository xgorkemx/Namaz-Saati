shader_type spatial;
// Open sea / Golden Horn surface for the OpenStreetMap regions.
//
// Three scrolling wave normal layers in world space (swell, chop, ripples),
// faded with distance so the far sea does not shimmer. The surface is a
// smooth dielectric, so the sky, sun glints and screen-space reflections of
// the city do the work; the body colour shifts from deep blue-green looking
// down to a lighter, sun-scattered tone on the wave flanks.

render_mode cull_disabled;

uniform sampler2D wave_a : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wave_b : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 deep_color : source_color = vec3(0.012, 0.05, 0.065);
uniform vec3 scatter_color : source_color = vec3(0.04, 0.17, 0.17);
uniform float wave_strength = 1.0;

global uniform float city_night;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 nrm(sampler2D t, vec2 uv) {
	return texture(t, uv).xy * 2.0 - 1.0;
}

void fragment() {
	vec2 p = wpos.xz;
	float d = length(VERTEX);
	float t = TIME;
	vec2 swell = nrm(wave_a, p * 0.006 + t * vec2(0.0021, -0.0012));
	vec2 chop = nrm(wave_b, p * 0.031 + t * vec2(0.011, 0.007));
	vec2 ripple = nrm(wave_a, p * 0.11 + t * vec2(-0.017, 0.023));
	float near = 1.0 - smoothstep(60.0, 700.0, d);
	vec2 g = swell * 0.9 + chop * mix(0.25, 0.7, near) + ripple * 0.45 * near;
	g *= wave_strength;
	NORMAL_MAP = vec3(g * 0.5 + 0.5, 1.0);
	NORMAL_MAP_DEPTH = 1.0;

	// Body colour: more scattering where the wave faces the viewer.
	vec3 v = normalize(VIEW);
	float facing = clamp(dot(normalize(NORMAL), v), 0.0, 1.0);
	float crest = clamp(0.5 + 0.5 * (g.x * 0.6 + g.y * 0.4), 0.0, 1.0);
	vec3 body = mix(deep_color, scatter_color, crest * 0.6 * (1.0 - facing * 0.5));
	ALBEDO = body * mix(1.0, 0.35, city_night);
	METALLIC = 0.0;
	SPECULAR = 0.55;
	// Rougher in the distance: many waves per pixel blur the reflection.
	ROUGHNESS = mix(0.025, 0.14, smoothstep(80.0, 1800.0, d));
}
