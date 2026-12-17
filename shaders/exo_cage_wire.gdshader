shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

group_uniforms Wire;
uniform vec4 base_wire_color : source_color = vec4(0.03, 0.28, 0.42, 1.0);
uniform float base_energy : hint_range(0.0, 3.0) = 0.35;

group_uniforms Pulse;
// The spawner sets this to LEVELS.pillar_color; this default is for material preview.
uniform vec4 pulse_color : source_color = vec4(0.28, 0.85, 1.0, 1.0);
uniform float pulse_energy : hint_range(0.0, 8.0) = 2.4;
uniform float pulse_speed : hint_range(0.0, 8.0) = 1.9;
uniform float wave_frequency : hint_range(1.0, 15.0) = 3.5;
uniform float pulse_sharpness : hint_range(1.0, 20.0) = 9.0;

group_uniforms Distance;
uniform vec4 void_fog_color : source_color = vec4(0.01, 0.04, 0.06, 1.0);
uniform float fog_near : hint_range(5.0, 80.0) = 45.0;
uniform float fog_far : hint_range(60.0, 360.0) = 260.0;
uniform float fog_strength : hint_range(0.0, 1.0) = 0.45;
group_uniforms;

instance uniform float phase_offset = 0.0;
instance uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;

varying vec3 local_pos;
varying float cam_dist;

void vertex() {
	local_pos = VERTEX;
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	cam_dist = distance(CAMERA_POSITION_WORLD, world_pos);
}

void fragment() {
	float coord = local_pos.y * 0.7 + local_pos.x * 0.5 + local_pos.z * 0.4;
	float wave = sin(coord * wave_frequency - TIME * pulse_speed + phase_offset);
	float pulse = pow(max(0.0, wave), pulse_sharpness);
	vec3 wire_col = mix(base_wire_color.rgb * base_energy, pulse_color.rgb * pulse_energy, pulse);
	float fog_factor = smoothstep(fog_near, fog_far, cam_dist);
	vec3 final_color = mix(wire_col, void_fog_color.rgb, fog_factor * fog_strength);
	ALBEDO = mix(final_color, vec3(2.4, 2.8, 3.0), hit_flash);
	ALPHA = 1.0;
}
