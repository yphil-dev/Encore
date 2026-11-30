// Adapted from https://godotshaders.com/shader/energy-shield-with-hit-ripples-hex-grid-no-textures/
// Energy Shield with Hit Ripples by Pixel Dreamer Studio.
//
// MIT License
// Copyright (c) Pixel Dreamer Studio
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
render_mode blend_add, unshaded, depth_draw_never, cull_disabled;

uniform vec4 shield_color : source_color = vec4(0.25, 0.75, 1.0, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 1.0;
uniform float rim_power : hint_range(0.5, 8.0) = 2.6;
uniform float base_alpha : hint_range(0.0, 1.0) = 0.06;
uniform float hex_scale : hint_range(1.0, 40.0) = 9.0;
uniform float hex_line : hint_range(0.01, 0.4) = 0.08;
uniform float hex_strength : hint_range(0.0, 2.0) = 0.3;
uniform float scroll_speed : hint_range(-2.0, 2.0) = 0.12;
uniform float pulse_speed : hint_range(0.0, 8.0) = 1.4;
uniform float ripple_speed : hint_range(0.1, 6.0) = 1.8;
uniform float ripple_width : hint_range(0.02, 1.0) = 0.14;
uniform float ripple_life : hint_range(0.1, 4.0) = 1.1;
uniform float ripple_strength : hint_range(0.0, 6.0) = 1.4;
uniform float appear : hint_range(0.0, 1.0) = 1.0;
uniform float phase_offset = 0.0;
uniform vec4 hit_0 = vec4(0.0, 0.0, 1.0, -1.0);
uniform vec4 hit_1 = vec4(0.0, 0.0, 1.0, -1.0);
uniform vec4 hit_2 = vec4(0.0, 0.0, 1.0, -1.0);
uniform vec4 hit_3 = vec4(0.0, 0.0, 1.0, -1.0);

varying vec3 local_pos;


void vertex() {
	local_pos = VERTEX;
}


float hex_edge(vec2 point) {
	const vec2 hex_size = vec2(1.0, 1.7320508);
	vec4 cell = floor(vec4(point, point - vec2(0.5, 1.0)) / hex_size.xyxy) + 0.5;
	vec4 offset = vec4(point - cell.xy * hex_size, point - (cell.zw + 0.5) * hex_size);
	vec2 nearest = dot(offset.xy, offset.xy) < dot(offset.zw, offset.zw) ? offset.xy : offset.zw;
	nearest = abs(nearest);
	return 0.5 - max(dot(nearest, hex_size * 0.5), nearest.x);
}


float ripple(vec4 hit, vec3 point) {
	float age = hit.w;
	if (age < 0.0 || age > ripple_life) {
		return 0.0;
	}
	float distance_to_hit = distance(normalize(point), normalize(hit.xyz));
	float ring = 1.0 - smoothstep(0.0, ripple_width, abs(distance_to_hit - age * ripple_speed));
	float spot = (1.0 - smoothstep(0.0, ripple_width * 1.5, distance_to_hit)) * (1.0 - smoothstep(0.0, 0.25, age));
	float fade = 1.0 - age / ripple_life;
	return (ring + spot * 0.7) * fade * fade;
}


void fragment() {
	float fresnel = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), rim_power);
	vec3 normal_position = normalize(local_pos);
	float cols = floor(hex_scale * 3.0);
	float animation_time = TIME + phase_offset;
	vec2 hex_position = vec2(
		atan(normal_position.z, normal_position.x),
		asin(clamp(normal_position.y, -1.0, 1.0)) + animation_time * scroll_speed
	) * cols / 6.2831853;
	float hex = 1.0 - smoothstep(0.0, hex_line, hex_edge(hex_position));
	float pulse = 0.65 + 0.35 * sin(animation_time * pulse_speed + normal_position.y * 6.0);
	float ripples = ripple(hit_0, local_pos) + ripple(hit_1, local_pos) + ripple(hit_2, local_pos) + ripple(hit_3, local_pos);
	float shown = 1.0 - smoothstep(appear * 2.4 - 1.25, appear * 2.4 - 1.15, normal_position.y);
	float alpha = (base_alpha + fresnel * pulse + hex * hex_strength * (0.25 + fresnel + ripples) + ripples * ripple_strength) * shown;
	ALBEDO = shield_color.rgb * energy * alpha;
}
