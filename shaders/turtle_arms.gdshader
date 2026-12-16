shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

group_uniforms SkinSettings;
uniform vec4 scale_color : source_color = vec4(0.6, 0.573, 0.475, 1.0);
uniform vec4 spot_color : source_color = vec4(0.82, 0.921, 0.801, 1.0);
uniform vec4 crease_color : source_color = vec4(0.04, 0.10, 0.08, 1.0);
uniform float scale : hint_range(1.0, 40.0) = 12.0;
uniform float jitter : hint_range(0.0, 1.0) = 0.85;
uniform float crease_width : hint_range(0.01, 0.35) = 0.12;
uniform float spot_size : hint_range(0.0, 1.0) = 0.40;
uniform float bump_strength : hint_range(0.0, 3.0) = 0.5;
uniform float roughness_val : hint_range(0.0, 1.0) = 0.45;
group_uniforms;

vec2 hash2(vec2 p) {
	p = vec2(
		dot(p, vec2(127.1, 311.7)),
		dot(p, vec2(269.5, 183.3))
	);
	return fract(sin(p) * 43758.5453123);
}

vec3 voronoi_scales_2d(vec2 x) {
	vec2 n = floor(x);
	vec2 f = fract(x);

	vec2 mg, mr;
	float md = 8.0;
	float cell_seed = 0.0;

	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 rand_vec = hash2(n + g);
			vec2 o = rand_vec * jitter;
			vec2 r = g + o - f;
			float d = dot(r, r);

			if (d < md) {
				md = d;
				mr = r;
				mg = g;
				cell_seed = rand_vec.x;
			}
		}
	}

	float center_dist = sqrt(md);
	md = 8.0;

	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = mg + vec2(float(i), float(j));
			vec2 o = hash2(n + g) * jitter;
			vec2 r = g + o - f;

			if (dot(mr - r, mr - r) > 0.00001) {
				md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
			}
		}
	}

	return vec3(md, center_dist, cell_seed);
}

float get_scale_dome(vec2 uv) {
	vec3 v = voronoi_scales_2d(uv * scale);
	float dome = smoothstep(0.0, crease_width + 0.15, v.x);
	return pow(dome, 0.65);
}

void fragment() {
	vec2 uv = UV2;
	vec3 v = voronoi_scales_2d(uv * scale);

	float scale_mask = smoothstep(0.0, crease_width, v.x);
	float shade_var = mix(0.8, 1.2, v.z);
	float spot_mask = smoothstep(spot_size + 0.15, spot_size - 0.1, v.y) * step(0.35, v.z);

	vec3 pebble_col = mix(scale_color.rgb * shade_var, spot_color.rgb, spot_mask * 0.75);
	vec3 final_col = mix(crease_color.rgb, pebble_col, scale_mask);

	float eps = 0.001;
	float h0 = get_scale_dome(uv);
	float dx = (get_scale_dome(uv + vec2(eps, 0.0)) - h0) / eps;
	float dy = (get_scale_dome(uv + vec2(0.0, eps)) - h0) / eps;
	NORMAL_MAP = normalize(vec3(-dx * bump_strength * 0.05, -dy * bump_strength * 0.05, 1.0));

	ALBEDO = final_col;
	ROUGHNESS = mix(0.85, roughness_val, scale_mask);
}
