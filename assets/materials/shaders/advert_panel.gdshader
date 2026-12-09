shader_type spatial;
// Billboard / advert panel: the poster texture is back-lit at night
// (global city_night, 0 = day, 1 = night).

global uniform float city_night;
uniform sampler2D poster : source_color, filter_linear_mipmap;
uniform float day_glow = 0.15;
uniform float night_glow = 1.6;

void fragment() {
	vec3 c = texture(poster, UV).rgb;
	ALBEDO = c * 0.85;
	ROUGHNESS = 0.35;
	EMISSION = c * mix(day_glow, night_glow, city_night);
}
