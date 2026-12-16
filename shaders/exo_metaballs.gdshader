// Adapted from https://godotshaders.com
// Original shader by Davidoron, released under CC0.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

const int N_BALLS = 3;
const float EPSILON = 0.002;

uniform vec3 ball_pos[N_BALLS];
uniform float radi[N_BALLS];
uniform float blend_r = 0.22;
uniform vec3 base_color : source_color = vec3(0.03, 0.28, 0.42);
uniform vec3 fresnel_color : source_color = vec3(0.28, 0.85, 1.0);
uniform float fresnel_strength = 2.4;
uniform float fresnel_emission = 2.4;
uniform float min_alpha : hint_range(0.0, 1.0) = 0.16;
uniform float max_alpha : hint_range(0.0, 1.0) = 0.68;
uniform float motion_radius = 0.045;
uniform float motion_speed = 0.45;
uniform float phase_offset = 0.0;
uniform float damage_heat : hint_range(0.0, 1.0) = 0.0;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;


bool ray_box_intersect(vec3 ray_origin, vec3 ray_dir, vec3 box_min, vec3 box_max, out float t_min, out float t_max) {
	vec3 t1 = (box_min - ray_origin) / ray_dir;
	vec3 t2 = (box_max - ray_origin) / ray_dir;
	vec3 t_min_vec = min(t1, t2);
	vec3 t_max_vec = max(t1, t2);
	t_max = min(t_max_vec.x, min(t_max_vec.y, t_max_vec.z));
	t_min = max(t_min_vec.x, max(t_min_vec.y, t_min_vec.z));
	return t_max >= t_min;
}


float smooth_minimum(float a, float b, float blend) {
	float h = clamp(0.5 + 0.5 * (b - a) / blend, 0.0, 1.0);
	return mix(b, a, h) - blend * h * (1.0 - h);
}


vec3 animated_ball_position(int index) {
	float fi = float(index);
	float t = TIME * motion_speed + phase_offset;
	vec3 movement = vec3(
		sin(t * (0.62 + fi * 0.04) + fi * 2.094),
		cos(t * (0.54 + fi * 0.03) + fi * 2.094),
		sin(t * (0.68 + fi * 0.05) + fi * 4.188)
	);
	return clamp(ball_pos[index] + movement * motion_radius, vec3(-0.24), vec3(0.24));
}


float metaball_distance(vec3 point) {
	float distance_field = length(point - animated_ball_position(0)) - radi[0];
	for (int i = 1; i < N_BALLS; i++) {
		float ball_distance = length(point - animated_ball_position(i)) - radi[i];
		distance_field = smooth_minimum(distance_field, ball_distance, blend_r);
	}
	return distance_field;
}


vec3 estimate_normal(vec3 point) {
	float dx = metaball_distance(point + vec3(EPSILON, 0.0, 0.0)) - metaball_distance(point - vec3(EPSILON, 0.0, 0.0));
	float dy = metaball_distance(point + vec3(0.0, EPSILON, 0.0)) - metaball_distance(point - vec3(0.0, EPSILON, 0.0));
	float dz = metaball_distance(point + vec3(0.0, 0.0, EPSILON)) - metaball_distance(point - vec3(0.0, 0.0, EPSILON));
	return normalize(vec3(dx, dy, dz));
}


bool ray_march(vec3 ray_origin, vec3 ray_dir, float t_min, float t_max, out vec3 point) {
	float distance_along_ray = max(t_min, 0.0);
	const int MAX_STEPS = 40;
	for (int i = 0; i < MAX_STEPS; i++) {
		point = ray_origin + distance_along_ray * ray_dir;
		float distance_to_surface = metaball_distance(point);
		if (distance_to_surface < EPSILON) {
			return true;
		}
		distance_along_ray += distance_to_surface;
		if (distance_along_ray > t_max) {
			break;
		}
	}
	return false;
}


void fragment() {
	vec3 world_position = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 ray_origin = CAMERA_POSITION_WORLD;
	vec3 ray_dir = normalize(world_position - ray_origin);

	ray_origin = (inverse(MODEL_MATRIX) * vec4(ray_origin, 1.0)).xyz;
	ray_dir = normalize((inverse(MODEL_MATRIX) * vec4(ray_dir, 0.0)).xyz);

	float t_min;
	float t_max;
	if (!ray_box_intersect(ray_origin, ray_dir, vec3(-0.5), vec3(0.5), t_min, t_max)) {
		discard;
	}
	if (!FRONT_FACING) {
		if (t_min > 0.0) {
			discard;
		}
	}

	vec3 hit_point = vec3(0.0);
	if (!ray_march(ray_origin, ray_dir, t_min, t_max, hit_point)) {
		discard;
	}

	vec3 object_normal = estimate_normal(hit_point);
	vec3 view_direction = normalize(-ray_dir);
	float fresnel = pow(max(0.0, 1.0 - dot(object_normal, view_direction)), fresnel_strength);
	vec3 surface_color = base_color + fresnel_color * fresnel * fresnel_emission;
	float heat = smoothstep(0.0, 1.0, clamp(damage_heat, 0.0, 1.0));
	vec3 heated_color = mix(surface_color, vec3(1.0, 0.025, 0.0), heat * 0.92);
	heated_color += vec3(2.2, 0.12, 0.015) * pow(heat, 1.6);
	ALBEDO = mix(heated_color, vec3(1.0), hit_flash * 0.90) + vec3(hit_flash * 0.8);
	ALPHA = clamp(mix(min_alpha, max_alpha, fresnel) + hit_flash * 0.15, 0.08, 0.82);

	vec4 world_hit = MODEL_MATRIX * vec4(hit_point, 1.0);
	vec4 clip_hit = PROJECTION_MATRIX * VIEW_MATRIX * world_hit;
	DEPTH = clip_hit.z / clip_hit.w;
}
