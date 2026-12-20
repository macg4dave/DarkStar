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
// Depth of the pebbled finish on moulded casings. Zero for paint, metal and everything else.
uniform float mould : hint_range(0.0, 2.0) = 0.0;
uniform sampler2D mould_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D smudge_map : repeat_enable, filter_linear_mipmap_anisotropic;
// How far sunlight has yellowed the plastic. Each device has its own history.
instance uniform float age : hint_range(0.0, 1.0) = 0.35;
// Pebbles of about 1 mm, and smudges the size of a hand.
const float PEBBLES = 7.0;
const float SMUDGES = 2.7;

varying vec3 spot;
varying vec3 facing;
varying float lift;
varying float sunlit;

void vertex() {
	spot = VERTEX;
	facing = NORMAL;
	vec3 outward = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	lift = outward.y;
	// The window is towards negative Z.
	sunlit = clamp(0.7 + 0.3 * outward.y - 0.25 * outward.z, 0.0, 1.0);
}

float sample_noise(vec3 p, vec3 w) {
	return texture(noise, p.yz).r * w.x + texture(noise, p.xz).r * w.y + texture(noise, p.xy).r * w.z;
}

// Slope of the pebbles in model space, from three flat projections.
vec3 pebbles(vec3 p, vec3 w) {
	vec2 x = texture(mould_map, p.zy).xy * 2.0 - 1.0;
	vec2 y = texture(mould_map, p.xz).xy * 2.0 - 1.0;
	vec2 z = texture(mould_map, p.xy).xy * 2.0 - 1.0;
	return vec3(0.0, x.y, x.x) * w.x + vec3(y.x, 0.0, y.y) * w.y + vec3(z.x, z.y, 0.0) * w.z;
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
	if (mould > 0.0) {
		vec3 at = spot * SMUDGES;
		float smudge = texture(smudge_map, at.yz).g * w.x + texture(smudge_map, at.xz).g * w.y + texture(smudge_map, at.xy).g * w.z;
		// Hands polish the pebbles flat in patches, most of all along the edges.
		float polish = clamp(smoothstep(0.5, 0.72, broad) * grime * 1.3 + rubbed, 0.0, 1.0);
		ROUGHNESS = clamp(ROUGHNESS + (smudge - 0.36) * 0.9 - polish * 0.13, 0.12, 1.0);
		ALBEDO *= mix(vec3(1.0), vec3(0.97, 0.83, 0.5), age * sunlit * (0.75 + 0.5 * broad));
		vec3 bumps = pebbles(spot * PEBBLES, w) * mould * (1.0 - 0.6 * polish);
		NORMAL = normalize(normalize(NORMAL) + mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * bumps));
	}
}
