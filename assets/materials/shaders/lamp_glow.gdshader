shader_type spatial;
// Street-lamp bulb: faint by day, bright warm glow at night (city_night).

global uniform float city_night;
uniform vec3 glow_color : source_color = vec3(1.0, 0.78, 0.5);
uniform float night_energy = 9.0;

void fragment() {
	ALBEDO = mix(vec3(0.85), glow_color, 0.5);
	ROUGHNESS = 0.3;
	EMISSION = glow_color * mix(0.05, night_energy, city_night);
}
