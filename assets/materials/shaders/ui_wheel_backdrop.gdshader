shader_type canvas_item;
// Weapon wheel backdrop: blurred (screen mip LOD), desaturated and darkened
// copy of the game view with a radial vignette, faded by `fade`.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform float blur_lod = 2.6;
uniform float darken = 0.5;
uniform float desaturate = 0.45;
uniform vec2 focus = vec2(0.5, 0.5);

void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, blur_lod * fade).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(l), desaturate * fade);
	vec2 d = (UV - focus) * vec2(1.6, 1.0);
	float vig = smoothstep(0.25, 1.05, length(d));
	c *= mix(1.0, (1.0 - darken) * (1.0 - 0.55 * vig), fade);
	c = mix(c, c * vec3(0.92, 0.95, 1.0), fade);
	COLOR = vec4(c, 1.0);
}
