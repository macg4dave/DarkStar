shader_type spatial;
// Painted, moulded or metal surface with fine grain, uneven sheen, handling marks and settled dust.
// Works from object space, so models need no UVs.

uniform vec3 tint : source_color = vec3(0.8);
uniform float rough : hint_range(0.0, 1.0) = 0.5;
uniform float metal : hint_range(0.0, 1.0) = 0.0;
uniform float grain = 60.0;
uniform float bump : hint_range(0.0, 1.0) = 0.15;
uniform float uneven : hint_range(0.0, 1.0) = 0.2;
uniform float grime : hint_range(0.0, 1.0) = 0.2;
uniform float dust : hint_range(0.0, 1.0) = 0.2;
// Rubbing on rounded edges. Paint and plastic pale slightly and turn glossy, metal brightens.
uniform float rub : hint_range(0.0, 1.0) = 0.5;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 spot;
varying vec3 facing;
varying float lift;

void vertex() {
	spot = VERTEX;
	facing = NORMAL;
	lift = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
}

float sample_noise(vec3 p, vec3 w) {
	return texture(noise, p.yz).r * w.x + texture(noise, p.xz).r * w.y + texture(noise, p.xy).r * w.z;
}

#include "edge.gdshaderinc"

void fragment() {
	vec3 w = pow(abs(normalize(facing)), vec3(4.0));
	w /= w.x + w.y + w.z;
	float fine = sample_noise(spot * grain, w);
	float broad = sample_noise(spot * 2.3 + 0.37, w);
	float marks = smoothstep(0.35, 0.95, sample_noise(spot * 1.3 + 0.71, w)) * grime;
	float settled = smoothstep(0.7, 0.98, lift) * dust * (0.6 + 0.4 * broad);
	float rubbed = edge(VERTEX, normalize(NORMAL)) * smoothstep(0.3, 0.62, sample_noise(spot * 5.3 + 0.19, w)) * rub;
	ALBEDO = mix(mix(tint * (1.0 - marks * 0.3), tint * 1.25 + 0.03, rubbed * 0.55), vec3(0.42, 0.38, 0.31), settled * 0.3);
	METALLIC = metal * (1.0 - settled);
	ROUGHNESS = clamp(rough + (fine - 0.5) * 0.12 + (broad - 0.5) * uneven * 0.6 + marks * 0.15 + settled * 0.4 - rubbed * 0.14, 0.04, 1.0);
	// Bump from screen derivatives, faded out before the grain drops below a pixel.
	float texel = length(fwidth(spot)) * grain;
	float strength = bump * 0.0016 * (1.0 - smoothstep(0.02, 0.2, texel));
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 n = NORMAL;
	vec3 r1 = cross(dy, n);
	vec3 r2 = cross(n, dx);
	float det = dot(dx, r1);
	vec3 slope = sign(det) * (dFdx(fine) * r1 + dFdy(fine) * r2) * strength;
	NORMAL = normalize(max(abs(det), 1e-12) * n - slope);
}
