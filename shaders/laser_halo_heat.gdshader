shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec4 cold_albedo : source_color;
uniform vec4 cold_emission : source_color;
uniform float cold_emission_energy = 0.0;
uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform bool overheated = false;

varying vec2 ring_position;

void vertex() {
	ring_position = VERTEX.xz;
}

void fragment() {
	// Local +Z faces the ship; local -Z faces the muzzle.
	float arc = acos(clamp(ring_position.y / max(length(ring_position), 0.0001), -1.0, 1.0)) / PI;
	float edge = max(fwidth(arc) * 0.5, 0.001);
	float fill = heat >= 1.0 ? 1.0 : 1.0 - smoothstep(heat - edge, heat + edge, arc);
	vec3 resting_albedo = overheated ? vec3(0.30, 0.012, 0.004) : cold_albedo.rgb;
	vec3 resting_emission = overheated ? vec3(0.46, 0.018, 0.006) : cold_emission.rgb * cold_emission_energy;
	float resting_alpha = overheated ? 0.72 : cold_albedo.a;

	ALBEDO = mix(resting_albedo, vec3(0.60, 0.035, 0.010), fill);
	EMISSION = mix(resting_emission, vec3(1.0, 0.045, 0.012) * 1.38, fill);
	ALPHA = mix(resting_alpha, 1.0, fill);
}
