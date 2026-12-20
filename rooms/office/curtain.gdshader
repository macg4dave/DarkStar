shader_type spatial;
render_mode cull_disabled;
// Cloth folded between the strands that curtain.gd moves. UV is the place on the cloth.
uniform sampler2D strands : filter_nearest, repeat_disable;
uniform sampler2D folds : filter_linear, repeat_disable;
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bumps : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color;
uniform vec4 glow_through : source_color;
uniform float bumpiness = 1.0;
uniform float repeats = 3.0;
// Width of one fold laid flat, and the size of the whole cloth, in metres.
uniform float pleat = 0.19;
uniform vec2 size = vec2(1.5, 1.4);
// Sets the two curtains apart.
uniform float lean = 0.0;
// Height of the stitched hem.
const float HEM = 0.06;
const float STEP = 0.004;
varying float hollow;

// No two folds take up the same cloth or hang quite straight.
float share(float u) {
	return pleat * (1.0 + 0.09 * sin(u * 2.3 + lean) + 0.04 * sin(u * 5.1));
}

vec4 weights(float t) {
	return 0.5 * vec4(((2.0 - t) * t - 1.0) * t, (3.0 * t - 5.0) * t * t + 2.0,
			((4.0 - 3.0 * t) * t + 1.0) * t, (t - 1.0) * t * t);
}

vec4 slopes(float t) {
	return 0.5 * vec4((4.0 - 3.0 * t) * t - 1.0, (9.0 * t - 10.0) * t,
			(8.0 - 9.0 * t) * t + 1.0, (3.0 * t - 2.0) * t);
}

// A strand, carried on in a straight line past the edges of the cloth.
vec3 strand(ivec2 at) {
	ivec2 last = textureSize(strands, 0) - 1;
	ivec2 near = clamp(at, ivec2(0), last);
	vec3 point = texelFetch(strands, near, 0).xyz;
	if (at == near) {
		return point;
	}
	return 2.0 * point - texelFetch(strands, 2 * near - at, 0).xyz;
}

// The fourth value is how far the cloth stands in front of its strands, in metres.
vec4 place(vec2 cloth) {
	vec2 at = cloth * vec2(textureSize(strands, 0) - 1);
	ivec2 cell = min(ivec2(floor(at)), textureSize(strands, 0) - 2);
	cell = max(cell, ivec2(0));
	vec2 part = at - vec2(cell);
	vec4 across = weights(part.x);
	vec4 along = slopes(part.x);
	vec4 down = weights(part.y);
	vec3 middle = vec3(0.0);
	vec3 way = vec3(0.0);
	for (int j = 0; j < 4; j++) {
		for (int i = 0; i < 4; i++) {
			vec3 point = strand(cell + ivec2(i - 1, j - 1));
			middle += point * across[i] * down[j];
			way += point * along[i] * down[j];
		}
	}
	float wide = max(length(way.xz), 0.0001);
	vec3 ahead = vec3(way.x, 0.0, way.z) / wide;
	vec3 front = vec3(-ahead.z, 0.0, ahead.x) * sign(ahead.x);
	vec2 table = vec2(textureSize(folds, 0));
	float turn = fract(at.x + 0.09 * cloth.y * sin(cloth.y * 3.0 + at.x * 1.7 + lean)
			+ 0.05 * sin(cloth.y * 6.5 - at.x * 0.9));
	float taken = share(at.x);
	vec2 fold = texture(folds, vec2((turn * (table.x - 1.0) + 0.5) / table.x, wide / taken)).rg
			* taken;
	// Smaller creases run down from the rings and fade out.
	fold.y += 0.0035 * sin(at.x * 14.0 + cloth.y * 2.0) * (1.0 - cloth.y);
	return vec4(middle + ahead * fold.x + front * fold.y, fold.y);
}

void vertex() {
	vec4 here = place(UV);
	vec3 at = here.xyz;
	hollow = smoothstep(0.035, -0.04, here.w);
	vec2 far = step(vec2(0.5), UV) * -2.0 + 1.0;
	vec3 across = (place(UV + vec2(STEP * far.x, 0.0)).xyz - at) * far.x;
	vec3 down = (place(UV + vec2(0.0, STEP * 4.0 * far.y)).xyz - at) * far.y;
	VERTEX = at;
	TANGENT = normalize(across);
	BINORMAL = normalize(-down);
	NORMAL = normalize(cross(TANGENT, BINORMAL));
	UV *= size;
}

void fragment() {
	vec2 at = UV * repeats;
	float seam = size.y - HEM - UV.y;
	float hem = step(seam, 0.0);
	// The thread pulls the cloth in along the top of the hem.
	float pulled = 1.0 - smoothstep(0.0, 0.004, abs(seam));
	ALBEDO = texture(picture, at).rgb * tint.rgb * (1.0 - 0.3 * pulled);
	NORMAL_MAP = texture(bumps, at).rgb;
	NORMAL_MAP_DEPTH = bumpiness;
	ROUGHNESS = texture(roughness, at).g;
	// Little light gets down between the folds.
	AO = 1.0 - 0.6 * hollow;
	AO_LIGHT_AFFECT = 0.7;
	// Two layers of cloth let through less light.
	BACKLIGHT = glow_through.rgb * (1.0 - 0.6 * hem);
}
