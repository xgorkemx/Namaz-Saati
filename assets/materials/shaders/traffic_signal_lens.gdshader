shader_type spatial;
// Traffic signal lens. The signal cycle runs on the shader clock so every
// signal in the city animates with zero script cost. Approaches on the
// east-west axis use phase_offset 0, north-south 0.5 (opposite phase).
//   0.00-0.40 green, 0.40-0.50 amber, 0.50-1.00 red   (cycle_seconds = 30)

uniform int lamp = 0; // 0 red, 1 amber, 2 green
uniform float phase_offset = 0.0;
uniform float cycle_seconds = 30.0;
uniform float glow = 6.0;

const vec3 COLORS[3] = vec3[3](vec3(1.0, 0.08, 0.04), vec3(1.0, 0.55, 0.02), vec3(0.1, 1.0, 0.45));

void fragment() {
	float t = fract(TIME / cycle_seconds + phase_offset);
	float on;
	if (lamp == 2) {
		on = step(t, 0.4);
	} else if (lamp == 1) {
		on = step(0.4, t) * step(t, 0.5);
	} else {
		on = step(0.5, t);
	}
	vec3 c = COLORS[lamp];
	ALBEDO = c * mix(0.08, 0.35, on);
	ROUGHNESS = 0.15;
	EMISSION = c * on * glow;
}
