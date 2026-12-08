shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.0, 0.65, 0.85, 1.0);
uniform vec4 rim_color : source_color = vec4(0.35, 1.0, 0.95, 1.0);
uniform vec4 pulse_color : source_color = vec4(1.0, 0.25, 0.75, 1.0); // Hot pink/magenta contrast pulse

uniform float rim_power : hint_range(0.5, 2.0) = 0.4;
uniform float rim_intensity : hint_range(0.0, 1.0) = 0.1;
uniform float pulse_speed : hint_range(0.1, 10.0) = 0.8;
uniform float ring_thickness : hint_range(0.01, 0.5) = 0.08;
uniform float pulse_rarity : hint_range(0.0, 0.99) = 0.42; // Higher = rarer pulses
uniform float time_offset = 0.0; // Set a random value per octopus instance so they don't sync
uniform float roughness_val : hint_range(0.0, 1.0) = 0.25;
uniform float metallic_val : hint_range(0.0, 1.0) = 0.15;

varying vec3 local_pos;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);

	// Split timeline into discrete travel cycles with random speed jitter
	float t = (TIME + time_offset) * pulse_speed;
	float cycle_id = floor(t);
	float cycle_progress = fract(t);

	// Random roll per cycle: only fire if roll exceeds pulse_rarity
	float roll = hash11(cycle_id * 17.31);
	float active = step(pulse_rarity, roll);

	// Travel across the mesh's local Y span (-2.0 to +2.0) and isolate a thin ring
	float ring_y = mix(-2.0, 2.0, cycle_progress);
	float dist_to_ring = abs(local_pos.y - ring_y);
	float thin_ring = (1.0 - smoothstep(0.0, ring_thickness, dist_to_ring)) * active;

	vec3 glow = (rim_color.rgb * fresnel * rim_intensity) + (pulse_color.rgb * thin_ring * 1.6);

	ALBEDO = base_color.rgb;
	ROUGHNESS = roughness_val;
	METALLIC = metallic_val;
	EMISSION = (base_color.rgb * 0.45) + glow;
}
