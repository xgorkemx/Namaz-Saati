shader_type spatial;
// Clay roof tiles for the OpenStreetMap hip roofs.
// UV = (metres along the eave, metres up the slope); COLOR = tile tint.
// Rows of overlapping barrel tiles: rounded tile profile across (as a normal,
// so low sun rakes over the tiles), a step at each course, per-tile tone
// variation, moss / soot towards the eave. The tangent frame comes from
// screen-space derivatives, so the mesh needs no tangents.

render_mode cull_back;

uniform float row_h = 0.32;
uniform float tile_w = 0.24;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void uv_frame(vec3 N, vec3 p, vec2 uv, out vec3 T, out vec3 B) {
	vec3 dp1 = dFdx(p);
	vec3 dp2 = dFdy(p);
	vec2 duv1 = dFdx(uv);
	vec2 duv2 = dFdy(uv);
	vec3 dp2perp = cross(dp2, N);
	vec3 dp1perp = cross(N, dp1);
	float sg = dot(dp1, dp2perp) < 0.0 ? -1.0 : 1.0;
	T = normalize((dp2perp * duv1.x + dp1perp * duv2.x) * sg + vec3(1e-6));
	B = normalize((dp2perp * duv1.y + dp1perp * duv2.y) * sg + vec3(1e-6));
}

void fragment() {
	vec2 uv = UV;
	float row = floor(uv.y / row_h);
	float fy = fract(uv.y / row_h);
	float x = uv.x / tile_w + mod(row, 2.0) * 0.5;
	float col = floor(x);
	float fx = fract(x);
	float h = hash12(vec2(col, row));
	// Barrel profile across the tile and the shadow of the course above.
	float barrel = sin(fx * 3.14159);
	float course = smoothstep(0.0, 0.22, fy);
	vec3 tint = COLOR.rgb * (0.82 + 0.3 * h);
	tint *= 0.75 + 0.25 * barrel;
	tint *= 0.7 + 0.3 * course;
	// Soot / lichen streaks, stronger near the eave.
	float dirt = hash12(vec2(floor(uv.x * 1.5), floor(uv.y * 0.6)));
	tint = mix(tint, vec3(0.22, 0.22, 0.18), 0.18 * dirt * (1.0 - smoothstep(0.0, 3.0, uv.y)));
	ALBEDO = tint;
	ROUGHNESS = 0.74 - 0.14 * barrel;
	AO = 0.65 + 0.35 * course;
	AO_LIGHT_AFFECT = 0.4;

	// Normal: slope of the barrel across (d/dx of sin) and the course step
	// (each tile row tilts up towards its lower edge).
	float fade = 1.0 - smoothstep(20.0, 90.0, length(VERTEX));
	if (fade > 0.001) {
		vec3 N = normalize(NORMAL);
		vec3 T;
		vec3 B;
		uv_frame(N, VERTEX, UV, T, B);
		float gx = cos(fx * 3.14159) * 0.9;
		float gy = -0.35 * (1.0 - fy) + 0.9 * (1.0 - smoothstep(0.0, 0.12, fy));
		NORMAL = normalize(N - (gx * T + gy * B) * fade * 0.6);
	}
}
