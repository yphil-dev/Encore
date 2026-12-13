shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

// Colors tuned to match your cyan/green retro grid
uniform vec4 base_color : source_color = vec4(0.02, 0.12, 0.18, 0.85);
uniform vec4 fresnel_color : source_color = vec4(0.0, 1.0, 0.85, 1.0);
uniform vec4 hex_color : source_color = vec4(0.0, 0.85, 1.0, 1.0);

// Effect Controls
uniform float fresnel_power : hint_range(0.5, 8.0) = 2.5;
uniform float fresnel_intensity : hint_range(0.0, 10.0) = 3.0;
uniform float hex_scale : hint_range(0.05, 10.0) = 0.5;
uniform float hex_thickness : hint_range(0.01, 0.2) = 0.05;
uniform float hex_intensity : hint_range(0.0, 10.0) = 2.2;
uniform float scanline_speed : hint_range(0.0, 10.0) = 2.0;
uniform float scanline_density : hint_range(10.0, 200.0) = 60.0;

varying vec3 local_pos;

void vertex() {
	// Store object-space position so the hex grid stays locked to the turtle's body
	local_pos = VERTEX;
}

// Procedural 2D Hexagon Distance Function
float hex_dist(vec2 p) {
	p = abs(p);
	return max(dot(p, normalize(vec2(1.0, 1.73205))), p.x);
}

float hex_grid(vec2 uv) {
	vec2 r = vec2(1.0, 1.73205);
	vec2 h = r * 0.5;
	vec2 a = mod(uv, r) - h;
	vec2 b = mod(uv - h, r) - h;
	vec2 gv = dot(a, a) < dot(b, b) ? a : b;
	float dist = 0.5 - hex_dist(gv);
	return 1.0 - smoothstep(0.0, hex_thickness, dist);
}

void fragment() {
	// 1. Fresnel Rim Glow (highlights silhouette & low-poly edges)
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);
	vec3 rim_glow = fresnel_color.rgb * fresnel * fresnel_intensity;

	// 2. Top-down Hexagonal Grid (projects cleanly onto the turtle's shell)
	float hex = hex_grid(local_pos.xz * hex_scale);
	// Mask the hex pattern mostly to the upper shell (Y > 0)
	float top_mask = smoothstep(-0.05, 0.15, local_pos.y);
	vec3 hex_glow = hex_color.rgb * hex * top_mask * hex_intensity;

	// 3. Subtle Animated Hologram Scanlines
	float scanline = sin((local_pos.y * scanline_density) - (TIME * scanline_speed)) * 0.5 + 0.5;
	scanline = mix(0.85, 1.0, scanline);

	// Combine everything
	vec3 final_color = (base_color.rgb + rim_glow + hex_glow) * scanline;
	
	ALBEDO = final_color;
	// Make edges & hex lines solid while keeping the interior slightly translucent
	ALPHA = clamp(base_color.a + fresnel + (hex * top_mask * 0.5), 0.0, 1.0);
}
