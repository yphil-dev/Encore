shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.0, 0.65, 0.85, 1.0);
uniform vec4 rim_color : source_color = vec4(0.35, 1.0, 0.95, 1.0);
uniform vec4 pulse_color : source_color = vec4(1.0, 0.25, 0.75, 1.0);

uniform float base_alpha : hint_range(0.05, 1.0, 0.01) = 0.35;
uniform float rim_power : hint_range(0.5, 5.0, 0.1) = 2.0;
uniform float rim_intensity : hint_range(0.0, 2.0, 0.05) = 0.85;
uniform float cycle_seconds : hint_range(1.0, 20.0, 0.5) = 5.0; // Total seconds per cycle
uniform float sweep_duration : hint_range(0.3, 5.0, 0.1) = 3.8; // Seconds it takes the ring to travel head -> tips
uniform float sweep_top : hint_range(-2.0, 5.0, 0.1) = 1.0;
uniform float sweep_bottom : hint_range(-10.0, 2.0, 0.1) = -2.5;
uniform float ring_thickness : hint_range(0.02, 0.8, 0.01) = 0.14;
uniform float pulse_rarity : hint_range(0.0, 0.95, 0.01) = 0.30; // 0.0 = every cycle, 0.35 = ~65% of cycles
instance uniform float time_offset = 0.0;
uniform float roughness_val : hint_range(0.0, 1.0, 0.01) = 0.15;
uniform float metallic_val : hint_range(0.0, 1.0, 0.01) = 0.1;

varying float local_y;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	local_y = VERTEX.y;
}

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);

	float total_t = TIME + time_offset;
	float cycle_id = floor(total_t / cycle_seconds);
	float time_in_cycle = mod(total_t, cycle_seconds);

	float roll = hash11(cycle_id * 17.31);
	float active = step(pulse_rarity, roll) * step(time_in_cycle, sweep_duration);
	float sweep_t = clamp(time_in_cycle / sweep_duration, 0.0, 1.0);

	float ring_y = mix(sweep_top, sweep_bottom, sweep_t);
	float dist_to_ring = abs(local_y - ring_y);
	float thin_ring = (1.0 - smoothstep(0.0, ring_thickness, dist_to_ring)) * active;

	vec3 glow = (rim_color.rgb * fresnel * rim_intensity) + (pulse_color.rgb * thin_ring * 2.2);

	ALBEDO = base_color.rgb;
	ROUGHNESS = roughness_val;
	METALLIC = metallic_val;
	EMISSION = (base_color.rgb * 0.4) + glow;
	ALPHA = clamp(base_alpha + fresnel * 0.55 + thin_ring * 0.65, 0.0, 1.0);
}
