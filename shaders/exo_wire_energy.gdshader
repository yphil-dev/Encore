// 3D Exo wire-energy shader for Godot 4.
// Noise functions adapted from "Laser Beam and Lightning Shader".
// MIT License. Original copyright (c) 2026 gennai (https://gennai.itch.io)
// Source: https://godotshaders.com/shader/laser-and-lightning-beam/
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec4 base_wire_color : source_color = vec4(0.03, 0.28, 0.42, 1.0);
uniform vec4 pulse_color : source_color = vec4(0.28, 0.85, 1.0, 1.0);
uniform vec4 void_fog_color : source_color = vec4(0.01, 0.04, 0.06, 1.0);
uniform float base_energy : hint_range(0.1, 3.0) = 0.42;
uniform float pulse_energy : hint_range(0.5, 8.0) = 2.7;
uniform float flow_speed : hint_range(0.0, 5.0) = 0.75;
uniform float noise_scale : hint_range(0.5, 12.0) = 3.8;
uniform float filament_sharpness : hint_range(0.5, 8.0) = 2.8;
uniform float breathe_amount : hint_range(0.0, 0.08) = 0.012;
uniform float fog_near : hint_range(5.0, 80.0) = 45.0;
uniform float fog_far : hint_range(60.0, 360.0) = 260.0;
uniform float phase_offset = 0.0;

varying vec3 local_pos;
varying float cam_dist;

float exo_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float exo_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = exo_hash(i + vec3(0.0, 0.0, 0.0));
	float n100 = exo_hash(i + vec3(1.0, 0.0, 0.0));
	float n010 = exo_hash(i + vec3(0.0, 1.0, 0.0));
	float n110 = exo_hash(i + vec3(1.0, 1.0, 0.0));
	float n001 = exo_hash(i + vec3(0.0, 0.0, 1.0));
	float n101 = exo_hash(i + vec3(1.0, 0.0, 1.0));
	float n011 = exo_hash(i + vec3(0.0, 1.0, 1.0));
	float n111 = exo_hash(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float exo_fbm(vec3 p) {
	float value = 0.0;
	float amplitude = 0.55;
	for (int i = 0; i < 4; i++) {
		value += exo_noise(p) * amplitude;
		p = p * 2.03 + vec3(13.1, 7.7, 5.3);
		amplitude *= 0.5;
	}
	return value / 1.03125;
}

mat2 exo_rotate(float angle) {
	float s = sin(angle);
	float c = cos(angle);
	return mat2(vec2(c, -s), vec2(s, c));
}

void vertex() {
	local_pos = VERTEX;
	float breathe = 1.0 + sin(TIME * 1.35 + phase_offset) * breathe_amount;
	VERTEX *= breathe;
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	cam_dist = distance(CAMERA_POSITION_WORLD, world_pos);
}

void fragment() {
	float t = TIME * flow_speed;
	vec3 p = normalize(local_pos);
	p.xz = exo_rotate(t * 0.37 + phase_offset * 0.11) * p.xz;
	p.yz = exo_rotate(-t * 0.29 + phase_offset * 0.07) * p.yz;
	p.xy = exo_rotate(t * 0.19) * p.xy;

	float field_a = exo_fbm(p * noise_scale + vec3(t * 0.31, -t * 0.23, t * 0.17));
	float field_b = exo_fbm(p.zxy * (noise_scale * 1.65) + vec3(-t * 0.19, t * 0.27, t * 0.13) + phase_offset);
	float filaments = pow(smoothstep(0.48, 0.84, field_a), filament_sharpness);
	float sparks = pow(smoothstep(0.68, 0.94, field_b), 5.0);
	float energy = clamp(filaments * 0.86 + sparks * 1.35, 0.0, 1.0);
	energy *= 0.88 + 0.12 * sin(TIME * 2.1 + phase_offset + field_b * 8.0);

	vec3 wire_col = mix(base_wire_color.rgb * base_energy, pulse_color.rgb * pulse_energy, energy);
	float fog_factor = smoothstep(fog_near, fog_far, cam_dist);
	ALBEDO = mix(wire_col, void_fog_color.rgb, fog_factor * 0.45);
}
