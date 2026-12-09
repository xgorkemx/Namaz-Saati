shader_type spatial;
// Bullet tracer streak: an axial billboard (the quad turns around its own axis
// to face the camera), additive and unshaded. The mesh is a degenerate quad
// along local +Z (z = 0 head, z = 1 tail); UV.x picks the side, so the width is
// added here in world space and grows with camera distance to stay visible.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, world_vertex_coords;

global uniform float city_night;

uniform vec3 core_color : source_color = vec3(1.0, 0.95, 0.82);
uniform vec3 glow_color : source_color = vec3(1.0, 0.62, 0.22);
uniform float brightness = 9.0;
uniform float min_width = 0.014;
uniform float width_per_meter = 0.0018;

void vertex() {
	vec3 axis = normalize(MODEL_MATRIX[2].xyz);
	vec3 to_cam = CAMERA_POSITION_WORLD - VERTEX;
	float dist = max(length(to_cam), 0.001);
	vec3 side = cross(axis, to_cam / dist);
	if (dot(side, side) < 1e-6) {
		side = cross(axis, vec3(0.0, 1.0, 0.0));
	}
	side = normalize(side);
	VERTEX += side * (UV.x - 0.5) * max(min_width, dist * width_per_meter);
}

void fragment() {
	float across = abs(UV.x - 0.5) * 2.0;
	float along = UV.y; // 0 head -> 1 tail
	float core = exp(-across * across * 10.0);
	float body = (1.0 - across) * (1.0 - across);
	float fade = pow(1.0 - along, 1.3) * smoothstep(0.0, 0.04, along + 0.02);
	vec3 col = mix(glow_color, core_color, core);
	ALBEDO = col * brightness * (1.0 + 0.5 * city_night);
	ALPHA = clamp(body * fade, 0.0, 1.0);
}
