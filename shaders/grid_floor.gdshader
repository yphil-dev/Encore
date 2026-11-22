shader_type spatial;
render_mode unshaded;

uniform float scroll_z = 0.0;
uniform float tile_count_x = 44.0;
uniform float tile_count_z = 54.0;
uniform float line_thickness = 0.04;
uniform vec4 bg_color : source_color = vec4(0.03, 0.04, 0.08, 1.0);
uniform vec4 line_color : source_color = vec4(0.12, 0.72, 1.0, 1.0);

void fragment() {
	vec2 uv = vec2(UV.x * tile_count_x, UV.y * tile_count_z - scroll_z * 0.16);
	vec2 grid = abs(fract(uv - 0.5) - 0.5);
	float line = min(grid.x, grid.y);
	float mask = 1.0 - smoothstep(line_thickness * 0.5, line_thickness * 1.5, line);
	float horizon_fade = smoothstep(0.0, 0.45, UV.y);
	ALBEDO = mix(bg_color.rgb, line_color.rgb, mask * horizon_fade);
}
