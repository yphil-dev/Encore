shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 base_tint : source_color = vec3(0.18, 0.20, 0.24);
uniform vec3 irid_a : source_color = vec3(0.22, 0.85, 0.95);
uniform vec3 irid_b : source_color = vec3(0.76, 0.28, 0.96);
uniform vec3 irid_c : source_color = vec3(0.98, 0.68, 0.24);
uniform float irid_strength : hint_range(0.0, 1.5) = 0.58;
uniform float grain_scale = 18.0;
uniform float panel_scale = 1.65;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.90;
uniform float roughness_base : hint_range(0.04, 1.0) = 0.24;
uniform float drift_speed = 0.14;

varying vec3 local_pos;
varying vec3 local_nrm;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

vec3 oil_slick(float t) {
	vec3 ab = mix(irid_a, irid_b, smoothstep(0.0, 0.55, t));
	return mix(ab, irid_c, smoothstep(0.45, 1.0, t));
}

void vertex() {
	local_pos = VERTEX;
	local_nrm = NORMAL;
}

void fragment() {
	vec3 w = pow(abs(normalize(local_nrm)), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);

	// Anisotropic brushed metal along Z (nose-to-tail)
	float brush_y = noise2(vec2(local_pos.x * grain_scale, local_pos.z * 2.2));
	float brush_x = noise2(vec2(local_pos.y * grain_scale, local_pos.z * 2.2));
	float brush_z = noise2(vec2(local_pos.x * grain_scale * 0.6, local_pos.y * grain_scale * 0.6));
	float brush = brush_y * w.y + brush_x * w.x + brush_z * w.z;

	// Subtle forged panel seams
	vec2 grid = abs(fract(local_pos.xz * panel_scale - 0.5) - 0.5) / max(fwidth(local_pos.xz * panel_scale), vec2(0.002));
	float seam = 1.0 - clamp(min(grid.x, grid.y), 0.0, 1.0);
	seam *= 0.45;

	// Surreal nebula-tempered sheen driven by grazing angle + slow hull drift
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.3);
	float swirl = noise2(local_pos.xz * 0.9 + vec2(0.0, TIME * drift_speed)) * 0.65
		+ noise2(local_pos.zy * 1.7 - vec2(TIME * drift_speed * 0.6, 0.0)) * 0.35;
	float phase = fract(fresnel * 1.15 + swirl * 0.75 + local_pos.z * 0.08);
	vec3 irid = oil_slick(phase);

	vec3 metal = base_tint * (0.84 + brush * 0.32) * (1.0 - seam);
	ALBEDO = mix(metal, irid, clamp(fresnel * irid_strength + swirl * 0.14, 0.0, 0.72));
	METALLIC = clamp(metallic_base - seam * 0.35, 0.0, 1.0);
	ROUGHNESS = clamp(roughness_base + (0.5 - brush) * 0.14 + seam * 0.28, 0.06, 0.85);
	SPECULAR = 0.75;
	EMISSION = irid * pow(fresnel, 2.6) * (0.28 * irid_strength);
}
