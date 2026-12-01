// Adapted from https://godotshaders.com/shader/swaying-material/
// Original shader released under CC0.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform float sway_amount : hint_range(0.0, 1.0) = 0.1;
uniform float sway_scale : hint_range(0.0, 10.0) = 1.0;
uniform float sway_duration : hint_range(0.01, 10.0) = 2.0;
uniform vec3 sway_direction = vec3(1.0, 0.0, 0.0);
uniform float phase_offset = 0.0;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;


void vertex() {
	float sway_time = (TIME / max(sway_duration, 0.01)) * TAU + phase_offset;
	float sway = sin(VERTEX.y * sway_scale + sway_time) * sway_amount;
	VERTEX.xyz += sway * sway_direction;
}


void fragment() {
	ALBEDO = mix(albedo_color.rgb, vec3(1.0), hit_flash * 0.90);
	EMISSION = vec3(hit_flash * 1.8);
	METALLIC = metallic;
	ROUGHNESS = roughness;
	SPECULAR = specular;
	ALPHA = albedo_color.a * opacity;
}
