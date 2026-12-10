shader_type sky;
// Port Solano sky: gradient (same model as ProceduralSkyMaterial), sun disc
// with halo, procedural cumulus layer (fbm on a sky plane, lit toward the
// sun) and stars at night. Driven by scripts/environment/environment_controller.gd.

uniform vec3 sky_top_color : source_color = vec3(0.26, 0.47, 0.78);
uniform vec3 sky_horizon_color : source_color = vec3(0.74, 0.8, 0.87);
uniform vec3 ground_bottom_color : source_color = vec3(0.2, 0.19, 0.18);
uniform vec3 ground_horizon_color : source_color = vec3(0.62, 0.66, 0.7);
uniform float sky_curve = 0.12;
uniform float sun_angle_max = 20.0; // halo radius, degrees
uniform float sun_disc = 0.6; // disc radius, degrees
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.56;
uniform float cloud_scale = 0.32;
uniform vec2 cloud_offset = vec2(0.0);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.98, 0.95);
uniform vec3 cloud_shade : source_color = vec3(0.55, 0.6, 0.68);
uniform float night = 0.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 r = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 6; i++) {
		v += a * noise(p);
		p = r * p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float c = 1.0 - acos(clamp(abs(d.y), 0.0, 1.0)) / (PI * 0.5);
	vec3 col;
	if (d.y >= 0.0) {
		col = mix(sky_horizon_color, sky_top_color, clamp(1.0 - pow(1.0 - c, 1.0 / max(sky_curve, 0.01)), 0.0, 1.0));
	} else {
		// Below the horizon (only seen past the far plane, over the sea):
		// a gentle fade so the distant water / ground meets the horizon.
		col = mix(ground_horizon_color, ground_bottom_color, smoothstep(0.0, 0.45, c));
	}

	vec3 sun_col = vec3(0.0);
	vec3 sun_dir = vec3(0.0, 1.0, 0.0);
	float sun_amt = 0.0;
	if (LIGHT0_ENABLED) {
		sun_dir = LIGHT0_DIRECTION;
		sun_col = LIGHT0_COLOR * LIGHT0_ENERGY;
		float ang = degrees(acos(clamp(dot(sun_dir, d), -1.0, 1.0)));
		float halo = 1.0 - smoothstep(0.0, sun_angle_max, ang);
		col += sun_col * pow(halo, 6.0) * 0.35;
		if (!AT_CUBEMAP_PASS && d.y > -0.02) {
			sun_amt = 1.0 - smoothstep(sun_disc * 0.85, sun_disc, ang);
		}
	}

	// Stars (night only, above the horizon).
	if (night > 0.01 && d.y > 0.0) {
		vec2 sp = d.xz / (d.y + 1.0) * 700.0;
		float h = hash(floor(sp));
		float star = step(0.9992, h) * (0.6 + 0.4 * hash(floor(sp) + 3.1));
		col += vec3(star) * night * smoothstep(0.0, 0.25, d.y) * 1.4;
	}

	// Cloud layer: a plane at "height 1" seen from below.
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.08) * cloud_scale + cloud_offset;
		float n = fbm(uv);
		float cov = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage + 0.2, n);
		// Thicker toward the middle of each cloud -> darker base.
		float thick = smoothstep(1.0 - cloud_coverage, 1.05, n);
		// Light from the sun side: sample a little toward the sun.
		vec2 to_sun = normalize(sun_dir.xz + vec2(1e-4)) * 0.18;
		float n2 = fbm(uv + to_sun);
		float lit = clamp(0.55 + (n - n2) * 2.6, 0.0, 1.0);
		vec3 cc = mix(cloud_shade, cloud_lit, lit) * mix(1.0, 0.72, thick);
		// Silver lining near the sun.
		float near_sun = pow(max(dot(d, sun_dir), 0.0), 8.0);
		cc += sun_col * near_sun * (1.0 - thick) * 0.6;
		float fade = smoothstep(0.0, 0.08, d.y);
		cov *= fade;
		col = mix(col, cc, cov * 0.92);
		sun_amt *= 1.0 - cov;
	}
	col += sun_col * sun_amt * 6.0;
	COLOR = col;
}
