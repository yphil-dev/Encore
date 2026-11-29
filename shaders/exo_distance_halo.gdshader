shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 halo_color : source_color = vec4(0.1, 0.95, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 8.0) = 2.6;
uniform float near_visibility : hint_range(0.0, 1.0) = 0.12;
uniform float far_visibility : hint_range(0.0, 2.0) = 1.0;
uniform float distance_near : hint_range(0.0, 200.0) = 45.0;
uniform float distance_far : hint_range(20.0, 500.0) = 220.0;
uniform float pulse_rate : hint_range(0.0, 8.0) = 1.25;
uniform float phase_offset = 0.0;

varying float cam_dist;

void vertex() {
	vec3 world_center = NODE_POSITION_WORLD;
	cam_dist = distance(CAMERA_POSITION_WORLD, world_center);
	float scale_x = length(MODEL_MATRIX[0].xyz);
	float scale_y = length(MODEL_MATRIX[1].xyz);
	vec3 cam_right = INV_VIEW_MATRIX[0].xyz;
	vec3 cam_up = INV_VIEW_MATRIX[1].xyz;
	vec3 world_pos = world_center + cam_right * VERTEX.x * scale_x + cam_up * VERTEX.y * scale_y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_pos, 1.0);
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float d = length(p);
	if (d > 1.0) {
		discard;
	}

	float inner_clear = smoothstep(0.16, 0.46, d);
	float outer_fade = 1.0 - smoothstep(0.52, 1.0, d);
	float halo = pow(max(inner_clear * outer_fade, 0.0), 1.35);
	float distance_gain = smoothstep(distance_near, distance_far, cam_dist);
	float visibility = mix(near_visibility, far_visibility, distance_gain);
	float pulse = 0.88 + 0.12 * sin(TIME * pulse_rate + phase_offset);
	float strength = halo * visibility * pulse;

	ALBEDO = halo_color.rgb * intensity * strength;
	ALPHA = strength;
}
