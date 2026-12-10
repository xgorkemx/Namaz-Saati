shader_type spatial;
// Small light fixtures that glow only at night (global city_night, 0 day ..
// 1 night): minaret balcony lights, harbour lamps, stall bulbs.

global uniform float city_night;
uniform vec4 color : source_color = vec4(1.0, 0.82, 0.52, 1.0);
uniform float energy = 5.0;

void fragment() {
	ALBEDO = mix(vec3(0.75), color.rgb, 0.5) * 0.4;
	ROUGHNESS = 0.4;
	EMISSION = color.rgb * energy * city_night;
}
