shader_type spatial;
// Washing lines, laundry and Turkish flags on Istanbul facades.
//
// Mesh inputs (osm_region.gd, layer "cloth"):
//   UV     = piece-local coords: u along the rope / flag length (0 = hoist),
//            v downward from the rope / top edge (0..1)
//   UV2    = (type, phase)  type: 0 towel/sheet, 1 shirt, 2 trousers,
//            3 Turkish flag, 4 rope, 5 striped towel, 6 large facade flag
//   COLOR  = cloth colour (rope: rope colour)
//   NORMAL = the piece's plane normal (sway direction)
//
// The flag follows the Turkish Flag Law (No. 2893) construction sheet,
// in units of the flag width G: length 1.5 G, white hoist hem G/30, outer
// crescent circle Ø G/2 centred G/2 from the hem seam, inner circle Ø 0.4 G
// offset G/16 towards the fly, star circle Ø G/4 whose near edge is G/3 from
// the inner circle's near edge (star centre 0.8208 G), one point to the hoist.

render_mode cull_disabled;

global uniform float city_night;
uniform float wind = 1.0;

varying float ptype;
varying float pv;

void vertex() {
	ptype = UV2.x;
	float phase = UV2.y;
	pv = UV.y;
	int t = int(ptype + 0.5);
	vec3 n = NORMAL;
	if (t == 3) {
		// Flag on a balcony pole: a travelling wave towards the fly.
		float a = UV.x;
		VERTEX += n * sin(a * 7.0 - TIME * 4.2 * wind + phase) * 0.11 * a * wind;
		VERTEX += n * sin(UV.y * 3.0 + TIME * 2.3 + phase) * 0.03 * a;
	} else if (t == 6) {
		VERTEX += n * sin(UV.x * 5.0 - TIME * 1.6 + phase) * 0.035 * UV.y;
	} else if (t != 4) {
		// Laundry swings about the rope.
		float s = sin(TIME * 1.7 * wind + phase) + 0.35 * sin(TIME * 3.9 + phase * 2.3);
		VERTEX += n * s * 0.09 * UV.y * wind;
	}
}

float star5(vec2 p, float R) {
	// One point towards -x (the hoist).
	float r = length(p);
	float a = atan(p.y, p.x) - PI;
	float sector = 2.0 * PI / 5.0;
	float k = mod(a + sector * 0.5, sector) - sector * 0.5;
	vec2 q = r * vec2(cos(k), abs(sin(k)));
	float ri = R * 0.381966;
	vec2 T = vec2(R, 0.0);
	vec2 I = ri * vec2(cos(sector * 0.5), sin(sector * 0.5));
	vec2 e = I - T;
	vec2 w = q - T;
	return step(0.0, e.x * w.y - e.y * w.x);
}

vec3 turkish_flag(vec2 uv) {
	// uv: x 0..1 hoist->fly, y 0..1 top->bottom.
	vec3 red = vec3(0.768, 0.003, 0.0086); // #E30A17 in linear
	vec3 white = vec3(0.86);
	float G = 1.0;
	float x = uv.x * 1.5 * G;
	float y = uv.y * G - 0.5 * G;
	if (x < G / 30.0) {
		return white;
	}
	float xs = x - G / 30.0;
	float outer = step(length(vec2(xs - 0.5 * G, y)), 0.25 * G);
	float inner = step(length(vec2(xs - 0.5625 * G, y)), 0.2 * G);
	float crescent = outer * (1.0 - inner);
	float star = star5(vec2(xs - 0.8208 * G, y), 0.125 * G);
	return mix(red, white, max(crescent, star));
}

void fragment() {
	int t = int(ptype + 0.5);
	vec3 col = COLOR.rgb;
	float rough = 0.9;
	if (t == 1) {
		// Shirt: sleeves only along the top.
		if (UV.y > 0.32 && (UV.x < 0.2 || UV.x > 0.8)) {
			discard;
		}
	} else if (t == 2) {
		// Trousers: two legs.
		if (UV.y > 0.36 && abs(UV.x - 0.5) < 0.05) {
			discard;
		}
	} else if (t == 5) {
		col = mix(col, vec3(0.85), step(0.62, fract(UV.y * 5.0)));
	} else if (t == 3 || t == 6) {
		col = turkish_flag(UV);
		rough = 0.75;
	} else if (t == 4) {
		rough = 0.7;
	}
	// Seams and folds.
	if (t != 4) {
		col *= 0.94 + 0.06 * sin(UV.x * 19.0 + UV.y * 3.0);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.25;
	// Thin cloth: sunlight shines through.
	BACKLIGHT = t == 4 ? vec3(0.0) : col * 0.45;
}
