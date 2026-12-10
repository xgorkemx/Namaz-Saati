shader_type particles;
// Falling rain drops for RainEffect. A custom process shader instead of a
// ParticleProcessMaterial because the built-in "hide on contact" collision
// deactivates the drop *before* its collision sub-emitter runs, so no splash
// is ever spawned. Here the drop first emits its splash droplets, then dies.

uniform vec3 box_extents = vec3(9.0, 0.5, 9.0);
uniform vec3 direction = vec3(0.06, -1.0, 0.03);
uniform float speed = 17.0;
uniform float speed_random = 0.1;
uniform vec3 gravity = vec3(0.4, -2.0, 0.2);
// Splash droplets per landed drop (0 = no splash, the drop just vanishes).
uniform int splash_count = 3;

uint hash(uint x) {
	x = ((x >> uint(16)) ^ x) * uint(73244475);
	x = ((x >> uint(16)) ^ x) * uint(73244475);
	x = (x >> uint(16)) ^ x;
	return x;
}

float rand_from_seed(inout uint seed) {
	int k;
	int s = int(seed);
	if (s == 0) {
		s = 305420679;
	}
	k = s / 127773;
	s = 16807 * (s - k * 127773) - 2836 * k;
	if (s < 0) {
		s += 2147483647;
	}
	seed = uint(s);
	return float(seed % uint(65536)) / 65535.0;
}

void start() {
	uint seed = hash(NUMBER + uint(1) + RANDOM_SEED);
	if (rand_from_seed(seed) > AMOUNT_RATIO) {
		ACTIVE = false;
	}
	if (RESTART_POSITION) {
		vec3 p = vec3(rand_from_seed(seed), rand_from_seed(seed), rand_from_seed(seed)) * 2.0 - 1.0;
		mat4 local = mat4(vec4(1.0, 0.0, 0.0, 0.0), vec4(0.0, 1.0, 0.0, 0.0),
				vec4(0.0, 0.0, 1.0, 0.0), vec4(p * box_extents, 1.0));
		TRANSFORM = EMISSION_TRANSFORM * local;
	}
	if (RESTART_VELOCITY) {
		float v = speed * (1.0 + speed_random * (rand_from_seed(seed) * 2.0 - 1.0));
		VELOCITY = normalize(direction) * v;
	}
}

void process() {
	VELOCITY += gravity * DELTA;
	if (COLLIDED) {
		// Back onto the surface the drop hit, then splash and disappear.
		TRANSFORM[3].xyz += COLLISION_NORMAL * COLLISION_DEPTH;
		for (int i = 0; i < splash_count; i++) {
			emit_subparticle(TRANSFORM, vec3(0.0), vec4(1.0), vec4(0.0), FLAG_EMIT_POSITION);
		}
		ACTIVE = false;
	}
}
