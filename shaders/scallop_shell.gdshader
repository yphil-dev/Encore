shader_type spatial;

uniform sampler2D color_gradient : source_color;
uniform vec3 hinge_offset = vec3(0.0, 0.0, 0.0);
uniform float shell_radius = 0.9; // Matches your ~0.919m shell length from Blender
uniform float rib_strength : hint_range(0.0, 0.5) = 0.12;
uniform float rib_frequency = 28.0;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	// Distance from the hinge (0.0 at hinge -> 1.0 at outer rim)
	vec3 rel = local_pos - hinge_offset;
	float dist = clamp(length(rel.xz) / shell_radius, 0.0, 1.0);
	
	// Subtle radial ribs fanning out from the hinge
	float angle = atan(rel.x, rel.z);
	float ribs = sin(angle * rib_frequency) * 0.5 + 0.5;
	
	// Sample your custom gradient + add subtle rib shading
	vec3 base_col = texture(color_gradient, vec2(dist, 0.5)).rgb;
	ALBEDO = mix(base_col, base_col * (0.85 + 0.3 * ribs), rib_strength);
	
	// Subtle mother-of-pearl / shell sheen
	ROUGHNESS = 0.45;
	SPECULAR = 0.6;
}
