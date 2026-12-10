shader_type spatial;
// Wrought-iron balcony railing: vertical bars, top and bottom rails, alpha
// scissored so the facade shows through. UV = (metres along, metres up).

render_mode cull_disabled;

uniform vec3 iron : source_color = vec3(0.05, 0.05, 0.055);
uniform float bar_spacing = 0.12;

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float aa = max(fwidth(u), fwidth(v)) + 0.002;
	float bar = 1.0 - smoothstep(0.012 - aa, 0.012 + aa, abs(fract(u / bar_spacing) - 0.5) * bar_spacing);
	float rail = max(1.0 - smoothstep(0.03 - aa, 0.03 + aa, abs(v - 0.92)), 1.0 - smoothstep(0.025 - aa, 0.025 + aa, abs(v - 0.06)));
	float mask = max(bar, rail);
	if (mask < 0.5) {
		discard;
	}
	ALBEDO = iron;
	METALLIC = 0.6;
	ROUGHNESS = 0.45;
}
