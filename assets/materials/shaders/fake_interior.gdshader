shader_type spatial;
// Interior mapping for window "fake interior" planes.
//
// The kit's T_*_interior textures are one-point-perspective room renders (back
// wall ≈ 58% of the frame). For each pixel we cast the view ray into a virtual
// room box behind the facade (one room per 2 m bay and 3 m storey), then
// re-project the hit point with the same perspective the texture was rendered
// with. The room frame is derived from the surface normal, so it works for
// any facade orientation (modules and pre-assembled buildings alike).

render_mode cull_disabled;

uniform sampler2D room_a : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D room_b : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D room_c : source_color, filter_linear_mipmap_anisotropic;
uniform float bay_width = 2.0;
uniform float storey_height = 3.0;
// Normalised room depth matching the texture projection: back wall scale
// s = 1 / (1 + depth)  ->  depth = 1/0.58 - 1.
uniform float room_depth = 0.72;
uniform float interior_brightness = 0.55;
uniform float lights_on_ratio = 0.35;
uniform float emission_strength = 0.25;
// 0 = day, 1 = night (set by EnvironmentController): more rooms lit, brighter.
global uniform float city_night;

varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 local_cam;
varying vec3 instance_seed;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	local_cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	instance_seed = MODEL_MATRIX[3].xyz;
}

void fragment() {
	vec3 n = normalize(vec3(local_normal.x, 0.0, local_normal.z));
	vec3 view = normalize(local_pos - local_cam);
	// Looking at the plane from behind (interior side): flip the frame.
	if (dot(view, n) > 0.0) {
		n = -n;
	}
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), n));
	float u = dot(local_pos, right);
	float bay = floor(u / bay_width);
	float storey = floor((local_pos.y + 0.01) / storey_height);
	// Normalised room coordinates on the window plane, x/y in [-1, 1].
	vec3 o = vec3(
		(u - (bay + 0.5) * bay_width) / (bay_width * 0.5),
		(local_pos.y - (storey + 0.5) * storey_height) / (storey_height * 0.5),
		0.0);
	vec3 d = vec3(
		dot(view, right) / (bay_width * 0.5),
		view.y / (storey_height * 0.5),
		-dot(view, n) / (bay_width * 0.5));
	d = normalize(d);
	vec3 t_axis = (sign(d) - o) / d;
	t_axis.z = (room_depth - o.z) / d.z;
	float t = min(min(t_axis.x, t_axis.y), t_axis.z);
	vec3 hit = o + d * t;
	vec2 uv = 0.5 + 0.5 * hit.xy / (1.0 + hit.z);
	uv.y = 1.0 - uv.y;

	float h = hash13(instance_seed + vec3(bay * 7.13, storey * 3.71, bay * 1.31 + storey));
	vec3 room;
	if (h < 0.4) {
		room = texture(room_a, uv).rgb;
	} else if (h < 0.75) {
		room = texture(room_b, uv).rgb;
	} else {
		room = texture(room_c, uv).rgb;
	}
	float lit = step(fract(h * 13.7), mix(lights_on_ratio, 0.55, city_night));
	float tint = mix(0.75, 1.1, fract(h * 5.3));
	// Warm/cool variation between apartments at night.
	vec3 lamp_tint = mix(vec3(1.0, 0.82, 0.6), vec3(0.85, 0.92, 1.0), step(0.7, fract(h * 3.1)));
	ALBEDO = room * interior_brightness * tint * mix(1.0, 0.35, city_night);
	EMISSION = room * lit * mix(emission_strength, 1.6, city_night) * mix(vec3(1.0), lamp_tint, city_night);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
