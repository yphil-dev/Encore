shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform float strength : hint_range(0.0, 1.0) = 1.0;

varying vec3 shell_direction;

void vertex() {
	shell_direction = VERTEX;
}

void fragment() {
	vec3 radial = normalize(shell_direction);
	float ripple = sin(radial.x * 17.0 + radial.z * 22.0 - TIME * 11.0) * 0.018;
	float arc = min(abs(radial.y - radial.z * 0.17 + ripple), abs(dot(radial, vec3(0.78, 0.54, 0.32)) - ripple));
	float ribbon = 1.0 - smoothstep(0.025, 0.085, arc);
	float core = 1.0 - smoothstep(0.004, 0.022, arc);
	float silhouette = pow(clamp(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 5.0);
	vec3 energy = mix(vec3(1.0, 0.055, 0.38), vec3(1.0, 0.72, 0.89), core);
	ALBEDO = energy;
	EMISSION = energy * (0.65 + 0.85 * core);
	ALPHA = strength * max(silhouette * 0.75, ribbon * 0.67);
}
