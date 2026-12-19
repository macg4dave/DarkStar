shader_type spatial;
// Metre-scale contact marks on fixed surfaces. Sample the original PBR textures.
uniform sampler2D grain_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D color_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color;
uniform float repeats;
uniform float strength;
uniform int surface_kind;
varying vec3 point;
varying vec3 facing;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = MODEL_NORMAL_MATRIX * NORMAL;
}

float stain(vec2 pos, float radius, float grain) {
	float distance_to_rim = abs(length(pos) - radius + (grain - 0.5) * 0.002);
	float blur = max(0.0006, fwidth(distance_to_rim));
	return (1.0 - smoothstep(0.001, 0.002 + blur, distance_to_rim)) * smoothstep(0.27, 0.7, grain);
}

void fragment() {
	vec2 planar = surface_kind == 1 ? point.xz : vec2(
		abs(facing.x) > 0.5 ? point.z : point.x, -point.y);
	vec2 uv = (surface_kind == 0 ? UV : planar) * repeats;
	vec3 color = texture(color_map, uv).rgb * tint;
	float rough = texture(rough_map, uv).g;
	float fine = texture(grain_map, planar * 4.1).r;
	if (surface_kind == 0) {
		float grain = texture(grain_map, point.xz * 3.7).r;
		float rim = stain(point.xz - vec2(-0.808, -1.66), 0.035, grain);
		rim += 0.45 * stain(point.xz - vec2(-0.816, -1.657), 0.036, grain);
		float scuff = smoothstep(-0.709, -0.68, point.x) * (0.3 + fine);
		float scratch = smoothstep(0.71, 0.86, texture(grain_map, point.xz * vec2(2.1, 18.)).r);
		float patina = max(facing.y, 0.0) * (1.0 - smoothstep(-1.4, -1.21, point.x));
		color *= mix(vec3(1.), vec3(0.44, 0.19, 0.09), clamp(rim, 0., 1.));
		color = mix(color, vec3(0.46, 0.29, 0.14), scuff * 0.48 + scratch * 0.18);
		color = mix(color, vec3(0.38, 0.32, 0.27), patina * grain * 0.16);
		rough += 0.22 * rim + patina * 0.2 - scuff * 0.28;
	} else if (surface_kind == 1) {
		float track = length((point.xz - vec2(-0.25, -1.12)) * vec2(0.83, 1.0));
		float wear = 1.0 - smoothstep(0.29, 0.57, track + 0.08 * fine);
		color *= 1.0 + wear * (0.2 + fine * 0.3);
		rough -= wear * 0.13;
	} else {
		float scuff = (1.0 - smoothstep(0.09, 0.36, point.y)) * smoothstep(0.46, 0.8, fine);
		float touch = 1.0 - smoothstep(0.045, 0.16, distance(point, vec3(0.3, 1.14, 2.0)));
		color *= 1.0 - scuff * 0.35 - touch * fine * 0.38;
	}
	ALBEDO = color;
	ROUGHNESS = clamp(rough, 0.12, 1.0);
	NORMAL_MAP = texture(normal_map, uv).rgb;
	NORMAL_MAP_DEPTH = strength;
}
