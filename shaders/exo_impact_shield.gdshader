// Adapted from https://godotshaders.com/shader/energy-shield-with-impact-effect/
// Original shader by Dan, released under the MIT License.
//
// MIT License
// Copyright (c) Dan
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
shader_type spatial;
render_mode shadows_disabled, specular_disabled, ambient_light_disabled, unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec3 _shield_color : source_color = vec3(1.0, 0.02, 0.0);
uniform float _shield_color_brightness : hint_range(0.25, 20.0, 0.05) = 12.0;
uniform float _shield_intensity : hint_range(0.25, 5.0, 0.05) = 2.0;
uniform vec3 _rotation = vec3(0.1, 0.07, 0.03);
uniform float _shield_size : hint_range(-0.5, 0.5, 0.01) = 0.0;
uniform float _pulse_speed = 2.2;
uniform float _pulse_strength = 0.18;
uniform float _phase_offset = 0.0;
uniform vec3 _impact_origin = vec3(1.0, 0.0, 0.0);
uniform float _impact_frequency = 5.0;
uniform float _impact_density = 5.0;
uniform float _impact_amplitude = 6.0;
uniform float _impact_blend = 0.0;
uniform float _impact_radius = 1.1;
uniform float _impact_anim = 0.0;


float ripple_origin(vec3 vertex, vec3 origin) {
	return length(origin - vertex);
}


float fade_ripple(float origin_distance, float blend, float radius) {
	float clamped_blend = clamp(blend, 0.0, radius);
	return smoothstep(clamped_blend, -radius, origin_distance);
}


float compute_ripple(vec3 vertex, vec3 origin, float blend, float radius, float frequency, float density, float amplitude, float animation) {
	float origin_distance = ripple_origin(vertex, origin);
	float intensity = sin(animation * frequency - origin_distance * density) / amplitude;
	return intensity * fade_ripple(origin_distance, blend, radius);
}


float saturate(float value) {
	return clamp(value, 0.0, 1.0);
}


float compute_fresnel(vec3 normal, vec3 view_direction, float intensity) {
	float fresnel = saturate(1.0 - dot(normal, view_direction));
	return pow(fresnel, intensity);
}


vec3 rotate_vertex(vec3 vertex, vec3 speed) {
	speed *= (TIME + _phase_offset) * 5.0;
	mat4 x_rotation = mat4(
		vec4(1.0, 0.0, 0.0, 0.0),
		vec4(0.0, cos(speed.x), -sin(speed.x), 0.0),
		vec4(0.0, sin(speed.x), cos(speed.x), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
	mat4 y_rotation = mat4(
		vec4(cos(speed.y), 0.0, -sin(speed.y), 0.0),
		vec4(0.0, 1.0, 0.0, 0.0),
		vec4(sin(speed.y), 0.0, cos(speed.y), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
	mat4 z_rotation = mat4(
		vec4(cos(speed.z), -sin(speed.z), 0.0, 0.0),
		vec4(sin(speed.z), cos(speed.z), 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
	return (x_rotation * y_rotation * z_rotation * vec4(vertex, 1.0)).xyz;
}


void vertex() {
	VERTEX = rotate_vertex(VERTEX, _rotation);
	NORMAL = rotate_vertex(NORMAL, _rotation);
	vec3 world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float impact_ripple = compute_ripple(
		world_position,
		_impact_origin,
		_impact_blend,
		_impact_radius,
		_impact_frequency,
		_impact_density,
		_impact_amplitude,
		_impact_anim
	);
	float ambient_pulse = sin((TIME + _phase_offset) * _pulse_speed + VERTEX.y * 2.4) * _pulse_strength;
	VERTEX += NORMAL * (impact_ripple + _shield_size + ambient_pulse * 0.04);
}


void fragment() {
	float fresnel = compute_fresnel(NORMAL, VIEW, _shield_intensity);
	float pulse = 0.82 + 0.18 * sin((TIME + _phase_offset) * _pulse_speed);
	ALBEDO = fresnel * _shield_color_brightness * _shield_color * pulse;
	ALPHA = fresnel * pulse;
}
