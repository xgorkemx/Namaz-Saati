shader_type canvas_item;
// Pause-menu backdrop: the paused game world, blurred (screen mip levels)
// and darkened, with a soft vignette.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float blur : hint_range(0.0, 5.0) = 3.0;
uniform float dim : hint_range(0.0, 1.0) = 0.55;
uniform float amount : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE * 2.0;
	float lod = blur * amount;
	vec3 c = textureLod(screen_tex, SCREEN_UV, lod).rgb * 0.4;
	c += textureLod(screen_tex, SCREEN_UV + vec2(px.x, px.y) * lod, lod).rgb * 0.15;
	c += textureLod(screen_tex, SCREEN_UV + vec2(-px.x, px.y) * lod, lod).rgb * 0.15;
	c += textureLod(screen_tex, SCREEN_UV + vec2(px.x, -px.y) * lod, lod).rgb * 0.15;
	c += textureLod(screen_tex, SCREEN_UV + vec2(-px.x, -px.y) * lod, lod).rgb * 0.15;
	float v = smoothstep(1.1, 0.3, length(SCREEN_UV - 0.5));
	c *= mix(1.0, (1.0 - dim) * mix(0.75, 1.0, v), amount);
	c = mix(c, c * vec3(0.92, 0.96, 1.05), amount * 0.5);
	COLOR = vec4(c, 1.0);
}
