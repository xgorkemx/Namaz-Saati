shader_type canvas_item;
// Sniper scope overlay (full-screen ColorRect). Draws the circular lens
// with a black tube surround, slight chromatic fringing and darkening toward
// the rim, a subtle lens tint, and a crisp duplex mil-dot reticle with an
// illuminated centre dot. All reticle sizes are in pixels (`px_scale` =
// UI scale) and anti-aliased analytically so lines stay sharp at any
// resolution.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec2 rect_size = vec2(1600.0, 900.0);
uniform float fade : hint_range(0.0, 1.0) = 1.0;
// Lens radius as a fraction of the rect height.
uniform float lens_radius = 0.47;
uniform float chroma = 0.0045;
uniform vec4 lens_tint : source_color = vec4(0.93, 0.99, 0.96, 1.0);
uniform vec4 reticle_color : source_color = vec4(0.015, 0.015, 0.02, 1.0);
uniform vec4 dot_color : source_color = vec4(1.0, 0.16, 0.1, 1.0);
uniform float px_scale = 1.0;
uniform float line_px = 1.3;
uniform float post_px = 5.0;
uniform float mil_px = 30.0;

// Coverage of a band of half-width `hw` at distance `d` (1 px AA).
float band(float d, float hw) {
	return 1.0 - smoothstep(hw - 0.6, hw + 0.6, d);
}

// Coverage of a disc / ellipse.
float disc(vec2 p, vec2 r) {
	float d = length(p / r) - 1.0;
	float px = 1.0 / max(min(r.x, r.y), 0.5);
	return 1.0 - smoothstep(-px, px, d);
}

void fragment() {
	vec2 p = UV * rect_size - rect_size * 0.5;
	// Lens grows slightly while fading in (eye settling behind the scope).
	float R = lens_radius * rect_size.y * mix(0.86, 1.0, fade);
	float r = length(p);
	float nr = r / R;

	// --- Scene through the lens -----------------------------------------
	vec2 dir = p / max(r, 1.0);
	float ca = chroma * pow(clamp(nr, 0.0, 1.0), 3.0);
	vec3 col;
	col.r = texture(screen_tex, SCREEN_UV + dir * ca).r;
	col.g = texture(screen_tex, SCREEN_UV).g;
	col.b = texture(screen_tex, SCREEN_UV - dir * ca * 1.4).b;
	col *= lens_tint.rgb;
	// Darken toward the rim (exit-pupil shadow).
	col *= 1.0 - 0.6 * smoothstep(0.6, 1.0, nr);

	// --- Reticle ---------------------------------------------------------
	float s = px_scale;
	float lw = max(line_px * s, 1.0) * 0.5;
	float pw = max(post_px * s, 2.0) * 0.5;
	float ax = abs(p.x);
	float ay = abs(p.y);
	float inner = R * 0.5;
	float ret = 0.0;
	// Thin cross through the centre.
	ret = max(ret, band(ay, lw) * step(ax, inner + 1.0));
	ret = max(ret, band(ax, lw) * step(ay, inner + 1.0));
	// Thick posts outside (duplex), tapering in from the rim.
	float post_h = band(ay, pw) * smoothstep(inner - 1.0, inner + 1.0, ax);
	float post_v = band(ax, pw) * smoothstep(inner - 1.0, inner + 1.0, ay);
	ret = max(ret, max(post_h, post_v));
	// Mil dots (slightly oval like real reticles) and half-mil hash marks.
	float m = mil_px * s;
	float dr = max(2.3 * s, 1.5);
	for (int i = 1; i <= 8; i++) {
		float k = float(i) * m;
		if (k > inner - m * 0.4) {
			break;
		}
		ret = max(ret, disc(vec2(ax - k, p.y), vec2(dr * 0.8, dr)));
		ret = max(ret, disc(vec2(p.x, ay - k), vec2(dr, dr * 0.8)));
		// Half-mil ticks.
		float h = k - m * 0.5;
		float tick = 3.5 * s;
		ret = max(ret, band(abs(ax - h), lw) * step(ay, tick));
		ret = max(ret, band(abs(ay - h), lw) * step(ax, tick));
	}
	col = mix(col, reticle_color.rgb, ret * reticle_color.a);
	// Illuminated centre dot with a dark ring for contrast.
	float cd = max(1.7 * s, 1.2);
	col = mix(col, vec3(0.0), disc(p, vec2(cd + 1.2 * s)) * 0.8);
	col = mix(col, dot_color.rgb, disc(p, vec2(cd)));

	// --- Tube surround ---------------------------------------------------
	float edge = max(2.0 * s, 1.5);
	float outside = smoothstep(R - edge, R + edge, r);
	// Faint light ring on the lens edge (reflection on the bezel).
	float bezel = band(abs(r - R + edge), edge) * 0.18 * (0.6 + 0.4 * (-dir.y));
	col += vec3(bezel);
	// Soft gradient on the black tube so it does not look like a flat cut.
	vec3 tube = vec3(0.0) + vec3(0.02) * (1.0 - smoothstep(R, R + 60.0 * s, r));
	col = mix(col, tube, outside);

	COLOR = vec4(col, fade);
}
