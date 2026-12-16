shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

group_uniforms ScuteSettings;
uniform vec4 base_color : source_color = vec4(0.18, 0.36, 0.28, 1.0);
uniform vec4 ring_color : source_color = vec4(0.24, 0.45, 0.35, 1.0);
uniform vec4 groove_color : source_color = vec4(0.06, 0.14, 0.11, 1.0);
uniform float scale : hint_range(0.5, 4.5) = 2.2;
uniform float jitter : hint_range(0.0, 1.0) = 0.75;
uniform float groove_width : hint_range(0.01, 0.3) = 0.08;
uniform float ring_frequency : hint_range(0.0, 10.0) = 14.0;
uniform float ring_strength : hint_range(0.0, 1.0) = 0.35;
uniform float bump_strength : hint_range(0.0, 2.0) = 0.6;
uniform float roughness_val : hint_range(0.0, 1.0) = 0.45;
group_uniforms;

varying vec3 local_pos;

void vertex() {
	// Use local mesh coordinates so the pattern sticks to the turtle when it moves
	local_pos = VERTEX;
}

// 3D hash function for cell centers
vec3 hash3(vec3 p) {
	p = vec3(
		dot(p, vec3(127.1, 311.7, 74.7)),
		dot(p, vec3(269.5, 183.3, 246.1)),
		dot(p, vec3(113.5, 271.9, 124.6))
	);
	return fract(sin(p) * 43758.5453123);
}

// Returns vec2(edge_distance, center_distance)
vec2 voronoi_scutes(vec3 x) {
	vec3 n = floor(x);
	vec3 f = fract(x);

	vec3 mg, mr;
	float md = 8.0;

	// First pass: find nearest cell center
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 g = vec3(float(i), float(j), float(k));
				vec3 o = hash3(n + g) * jitter;
				vec3 r = g + o - f;
				float d = dot(r, r);

				if (d < md) {
					md = d;
					mr = r;
					mg = g;
				}
			}
		}
	}

	float center_dist = sqrt(md);
	md = 8.0;

	// Second pass: compute true Euclidean distance to cell borders
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 g = mg + vec3(float(i), float(j), float(k));
				vec3 o = hash3(n + g) * jitter;
				vec3 r = g + o - f;

				if (dot(mr - r, mr - r) > 0.00001) {
					md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
				}
			}
		}
	}

	return vec2(md, center_dist);
}

// Evaluates surface height for both color and bump mapping
float get_height(vec3 p) {
	vec2 v = voronoi_scutes(p * scale);
	float edge = smoothstep(0.0, groove_width, v.x);
	float rings = sin(v.x * ring_frequency) * 0.5 + 0.5;
	return edge - (rings * ring_strength * 0.2 * edge);
}

void fragment() {
	vec3 p = local_pos;
	vec2 v = voronoi_scutes(p * scale);

	// Scute border mask (0.0 in grooves, 1.0 on scute plate)
	float plate_mask = smoothstep(0.0, groove_width, v.x);

	// Concentric growth rings parallel to scute edges
	float rings = smoothstep(0.3, 0.7, sin(v.x * ring_frequency) * 0.5 + 0.5);

	// Mix colors
	vec3 plate_col = mix(base_color.rgb, ring_color.rgb, rings * ring_strength);
	vec3 final_col = mix(groove_color.rgb, plate_col, plate_mask);

	// Finite-difference normal perturbation for 3D groove depth
	float eps = 0.005;
	float h0 = get_height(p);
	vec3 grad = vec3(
		get_height(p + vec3(eps, 0.0, 0.0)) - h0,
		get_height(p + vec3(0.0, eps, 0.0)) - h0,
		get_height(p + vec3(0.0, 0.0, eps)) - h0
	) / eps;

	// Transform local gradient into view space for NORMAL
	vec3 view_grad = (VIEW_MATRIX * (MODEL_MATRIX * vec4(grad, 0.0))).xyz;
	NORMAL = normalize(NORMAL - view_grad * bump_strength * 0.05);

	ALBEDO = final_col;
	ROUGHNESS = mix(0.85, roughness_val, plate_mask);
}
