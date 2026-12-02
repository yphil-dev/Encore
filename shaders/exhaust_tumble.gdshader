shader_type particles;

uniform float speed_min = 4.0;
uniform float speed_max = 6.0;
uniform float spread_deg = 1.5;
uniform float scale_min = 0.28;
uniform float scale_max = 0.48;
uniform float spin_speed = 9.0;
uniform vec3 ship_velocity = vec3(0.0);
uniform sampler2D scale_curve : repeat_disable;
uniform sampler2D color_ramp : repeat_disable;

float hash(uint n) {
	n = (n << 13U) ^ n;
	n = n * (n * n * 15731U + 789221U) + 1376312589U;
	return float(n & uint(0x7fffffffU)) / float(0x7fffffff);
}

mat3 rot_xyz(vec3 a) {
	vec3 s = sin(a);
	vec3 c = cos(a);
	mat3 rx = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c.x, s.x), vec3(0.0, -s.x, c.x));
	mat3 ry = mat3(vec3(c.y, 0.0, -s.y), vec3(0.0, 1.0, 0.0), vec3(s.y, 0.0, c.y));
	mat3 rz = mat3(vec3(c.z, s.z, 0.0), vec3(-s.z, c.z, 0.0), vec3(0.0, 0.0, 1.0));
	return rz * ry * rx;
}

void start() {
	uint seed = NUMBER + RANDOM_SEED;
	float r1 = hash(seed * 3U + 1U);
	float r2 = hash(seed * 3U + 2U);
	float r3 = hash(seed * 3U + 3U);
	float r4 = hash(seed * 3U + 4U);
	float r5 = hash(seed * 3U + 5U);

	// Tight straight jet cone along +Z
	float max_ang = radians(spread_deg);
	float theta = r1 * 6.2831853;
	float phi = r2 * max_ang;
	vec3 dir = vec3(sin(phi) * cos(theta), sin(phi) * sin(theta), cos(phi));

	float spd = mix(speed_min, speed_max, r3);
	VELOCITY = (EMISSION_TRANSFORM * vec4(dir * spd, 0.0)).xyz + (ship_velocity * 0.98);

	// Random initial 3D orientation
	vec3 init_ang = vec3(r1, r2, r3) * 6.2831853;
	float base_sc = mix(scale_min, scale_max, r4);
	mat3 rot = rot_xyz(init_ang);

	TRANSFORM[0].xyz = rot[0] * base_sc;
	TRANSFORM[1].xyz = rot[1] * base_sc;
	TRANSFORM[2].xyz = rot[2] * base_sc;
	TRANSFORM[3].xyz = EMISSION_TRANSFORM[3].xyz;

	// Store per-particle random spin axis/speed and lifetime progress in CUSTOM
	CUSTOM.x = (r3 - 0.5) * 2.0 * spin_speed;
	CUSTOM.y = (r4 - 0.5) * 2.0 * spin_speed;
	CUSTOM.z = (r5 - 0.5) * 2.0 * spin_speed;
	CUSTOM.w = 0.0;

	COLOR = texture(color_ramp, vec2(0.0, 0.0));
}

void process() {
	CUSTOM.w += DELTA / LIFETIME;
	float t = clamp(CUSTOM.w, 0.0, 1.0);

	// Independent 3D tumble every frame
	mat3 spin = rot_xyz(CUSTOM.xyz * DELTA);
	TRANSFORM[0].xyz = spin * TRANSFORM[0].xyz;
	TRANSFORM[1].xyz = spin * TRANSFORM[1].xyz;
	TRANSFORM[2].xyz = spin * TRANSFORM[2].xyz;

	// Apply scale curve cleanly without losing rotation
	float prev_t = clamp(t - (DELTA / LIFETIME), 0.0, 1.0);
	float s_prev = max(texture(scale_curve, vec2(prev_t, 0.0)).r, 0.001);
	float s_now = max(texture(scale_curve, vec2(t, 0.0)).r, 0.001);
	float ratio = s_now / s_prev;
	TRANSFORM[0].xyz *= ratio;
	TRANSFORM[1].xyz *= ratio;
	TRANSFORM[2].xyz *= ratio;

	// Fire gradient over particle lifetime (yellow-white -> orange -> deep red)
	COLOR = texture(color_ramp, vec2(t, 0.0));
}
