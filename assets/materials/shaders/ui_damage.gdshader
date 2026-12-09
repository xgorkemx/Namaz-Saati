shader_type canvas_item;
// Red damage vignette: blood-red edges whose reach and opacity follow
// `intensity` (0..1), with a slow uneven pulse so it does not look like a
// flat frame.

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.62, 0.02, 0.02, 1.0);
uniform vec2 rect_size = vec2(1600.0, 900.0);

void fragment() {
	vec2 p = UV - 0.5;
	p.x *= rect_size.x / max(rect_size.y, 1.0);
	float aspect = rect_size.x / max(rect_size.y, 1.0);
	// Distance to the screen edge, normalised by the half-height.
	float ex = (0.5 * aspect - abs(p.x)) / 0.5;
	float ey = (0.5 - abs(p.y)) / 0.5;
	float e = min(ex, ey * 1.15);
	float r = length(p / vec2(aspect, 1.0)) * 2.0;
	float reach = mix(0.18, 0.62, intensity);
	float wobble = 0.04 * sin(TIME * 2.3 + atan(p.y, p.x) * 3.0);
	float a = 1.0 - smoothstep(0.0, reach + wobble, e);
	a = max(a, smoothstep(0.75, 1.45, r) * 0.6);
	a *= clamp(intensity * 1.15, 0.0, 0.92);
	COLOR = vec4(tint.rgb * (0.7 + 0.3 * a), a);
}
