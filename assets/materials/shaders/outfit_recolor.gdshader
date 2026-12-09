shader_type spatial;
// HSV-window recolouring for stylised outfit textures. A pixel whose hue is in
// hue_N (0..1, wraps if x > y), saturation in sat_N and value in val_N takes
// colour_N, keeping the painted shading (relative value) of the texture.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic;
uniform bool use_normal = true;
uniform vec2 hue_0 = vec2(0.0, 0.0);
uniform vec2 sat_0 = vec2(2.0, 2.0);
uniform vec2 val_0 = vec2(0.0, 1.0);
uniform vec4 color_0 : source_color = vec4(1.0);
uniform vec2 hue_1 = vec2(0.0, 0.0);
uniform vec2 sat_1 = vec2(2.0, 2.0);
uniform vec2 val_1 = vec2(0.0, 1.0);
uniform vec4 color_1 : source_color = vec4(1.0);
uniform vec2 hue_2 = vec2(0.0, 0.0);
uniform vec2 sat_2 = vec2(2.0, 2.0);
uniform vec2 val_2 = vec2(0.0, 1.0);
uniform vec4 color_2 : source_color = vec4(1.0);

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

bool in_window(vec3 hsv, vec2 h, vec2 sat, vec2 val) {
	bool hue_ok = h.x <= h.y ? (hsv.x >= h.x && hsv.x <= h.y) : (hsv.x >= h.x || hsv.x <= h.y);
	return hue_ok && hsv.y >= sat.x && hsv.y <= sat.y && hsv.z >= val.x && hsv.z <= val.y;
}

vec3 apply(vec3 base, vec3 hsv, vec2 h, vec2 sat, vec2 val, vec4 col) {
	if (in_window(hsv, h, sat, val)) {
		float mid = 0.5 * (val.x + val.y);
		return col.rgb * clamp(hsv.z / max(mid, 0.05), 0.4, 1.5);
	}
	return base;
}

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb;
	// Windows are authored in sRGB (as seen in the texture), sampling is linear.
	vec3 hsv = rgb2hsv(pow(base, vec3(1.0 / 2.2)));
	vec3 c = apply(base, hsv, hue_0, sat_0, val_0, color_0);
	c = apply(c, hsv, hue_1, sat_1, val_1, color_1);
	c = apply(c, hsv, hue_2, sat_2, val_2, color_2);
	ALBEDO = c;
	vec4 orm = texture(orm_tex, UV);
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
}
