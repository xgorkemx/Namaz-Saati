// Port Solano — facade kit modules (assets/models/buildings/facade_kit.glb).
// One material for every module: the surface kind comes from UV2.x (see MAT
// in tools/blender/buildings/build_facade_kit.py), the surface colour from
// the vertex colour, and the building's wall tint + a random number from the
// MultiMesh per-instance custom data (rgb = tint, a = random).
shader_type spatial;
render_mode cull_back;

global uniform float city_night;

uniform vec3 lamp_color : source_color = vec3(1.0, 0.78, 0.5);

varying flat float v_mat;
varying flat vec3 v_tint;
varying flat float v_rnd;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	v_mat = floor(UV2.x * 16.0 + 0.5);
	v_tint = INSTANCE_CUSTOM.rgb;
	v_rnd = INSTANCE_CUSTOM.a;
}

void fragment() {
	vec3 col = COLOR.rgb;
	float rough = 0.86;
	float metal = 0.0;
	float spec = 0.4;
	vec3 emit = vec3(0.0);
	int id = int(v_mat + 0.5);
	vec2 uv = UV;
	if (id == 0) {                    // rendered plaster
		col *= v_tint;
	} else if (id == 1) {             // brick
		vec2 b = uv / vec2(0.24, 0.08);
		b.x += 0.5 * mod(floor(b.y), 2.0);
		vec2 f = fract(b);
		float mortar = max(1.0 - smoothstep(0.0, 0.05, f.x), 1.0 - smoothstep(0.0, 0.14, f.y));
		float v = hash(floor(b) + v_rnd);
		col = mix(v_tint * (0.78 + 0.34 * v), vec3(0.6, 0.57, 0.52), mortar);
		rough = 0.92;
	} else if (id == 2) {             // timber boards
		float row = uv.y / 0.17;
		float groove = smoothstep(0.0, 0.1, fract(row));
		float v = hash(vec2(floor(row), v_rnd * 17.0));
		col = v_tint * (0.86 + 0.14 * v) * mix(0.5, 1.0, groove);
		rough = 0.8;
	} else if (id == 3) {             // ashlar stone
		vec2 b = uv / vec2(0.64, 0.32);
		b.x += 0.5 * mod(floor(b.y), 2.0);
		vec2 f = fract(b);
		float joint = max(1.0 - smoothstep(0.0, 0.03, f.x), 1.0 - smoothstep(0.0, 0.06, f.y));
		float v = hash(floor(b));
		col *= mix(v_tint, vec3(0.74, 0.71, 0.65), 0.45) * (0.9 + 0.14 * v) * mix(1.0, 0.6, joint);
		rough = 0.9;
	} else if (id == 4) {             // painted trim, mouldings, doors
		rough = 0.7;
	} else if (id == 5) {             // iron / aluminium
		metal = 0.75;
		rough = 0.42;
	} else if (id == 6 || id == 11) { // window glass / shop glass
		rough = 0.06;
		spec = 0.75;
		float shop = float(id == 11);
		float lit = step(fract(v_rnd * 13.7), mix(0.05, mix(0.42, 0.8, shop), city_night));
		vec3 lamp = mix(lamp_color, vec3(0.86, 0.92, 1.0), step(0.8, fract(v_rnd * 71.3)) * 0.8);
		// A curtain behind part of the pane keeps daytime windows from looking empty.
		float curtain = step(0.45, fract(v_rnd * 5.3)) * step(fract(uv.x * 0.9 + v_rnd), 0.42) * (1.0 - shop);
		col = mix(col, vec3(0.62, 0.6, 0.55), curtain * 0.55);
		rough = mix(rough, 0.5, curtain);
		emit = lamp * lit * city_night * mix(1.1, 1.25, shop) * mix(1.0, 0.55, curtain);
	} else if (id == 7) {             // light trim in the building colour
		col = mix(v_tint, vec3(0.92, 0.9, 0.86), 0.55);
		rough = 0.75;
	} else if (id == 8) {             // louvred shutters
		col *= mix(0.55, 1.0, smoothstep(0.1, 0.55, fract(uv.y / 0.055)));
		rough = 0.65;
	} else if (id == 9) {             // glazed tile / mosaic panel
		vec2 f = fract(uv / 0.1);
		float joint = max(1.0 - smoothstep(0.0, 0.08, f.x), 1.0 - smoothstep(0.0, 0.08, f.y));
		col *= (0.82 + 0.3 * hash(floor(uv / 0.1))) * mix(1.0, 0.55, joint);
		rough = 0.28;
		spec = 0.6;
	} else if (id == 10) {            // concrete (takes a little of the building colour)
		float m = max(max(v_tint.r, v_tint.g), max(v_tint.b, 0.001));
		col *= mix(vec3(1.0), v_tint / m, 0.3) * (0.94 + 0.08 * hash(floor(uv / vec2(1.2, 0.6))));
		rough = 0.93;
	} else {                          // cladding panels
		vec2 f = fract(uv / vec2(1.5, 0.8125));
		float joint = max(1.0 - smoothstep(0.0, 0.012, f.x), 1.0 - smoothstep(0.0, 0.022, f.y));
		col *= v_tint * mix(1.0, 0.5, joint);
		rough = 0.55;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	EMISSION = emit;
}
