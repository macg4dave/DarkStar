shader_type spatial;
// Metre-scale contact marks on fixed surfaces, and worn edges on wooden furniture. Sample the original PBR textures.
uniform sampler2D grain_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D color_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color;
uniform float repeats;
uniform float strength;
uniform int surface_kind;
// Shifts the marks, so that repeated parts differ.
instance uniform float variation = 0.0;
// Where hands leave marks, in model space. The last number is the radius.
instance uniform vec4 handled = vec4(0.0);
// Way the grain runs, in model space. Only for surface_kind 4, which needs no UVs.
instance uniform vec3 along = vec3(1.0, 0.0, 0.0);
varying vec3 point;
varying vec3 facing;
varying vec3 spot;
varying vec3 side;
varying vec3 local;

void vertex() {
	spot = VERTEX + variation * vec3(1.7, 0.9, 2.3);
	side = NORMAL;
	local = VERTEX;
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = MODEL_NORMAL_MATRIX * NORMAL;
	if (surface_kind == 4) {
		// Across the grain, then up the picture, to match the mapping below.
		vec3 a = abs(NORMAL);
		vec3 n = a.x > a.y && a.x > a.z ? vec3(1.0, 0.0, 0.0) : (a.y > a.z ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0));
		vec3 up = abs(dot(n, along)) > 0.5 ? along.yzx : along;
		TANGENT = abs(cross(n, up));
		BINORMAL = -up;
	}
}

float stain(vec2 pos, float radius, float grain) {
	float distance_to_rim = abs(length(pos) - radius + (grain - 0.5) * 0.002);
	float blur = max(0.0006, fwidth(distance_to_rim));
	return (1.0 - smoothstep(0.001, 0.002 + blur, distance_to_rim)) * smoothstep(0.27, 0.7, grain);
}

#include "edge.gdshaderinc"

void fragment() {
	vec2 planar = surface_kind == 1 ? point.xz : vec2(
		abs(facing.x) > 0.5 ? point.z : point.x, -point.y);
	bool wood = surface_kind == 0 || surface_kind == 3;
	// The models run the grain along U, the picture runs it along V.
	vec2 uv = (wood ? UV.yx + variation * vec2(0.37, 0.61) : planar) * repeats;
	if (surface_kind == 4) {
		// Veneer at its real size, running the length of each board, with every board cut elsewhere.
		vec3 a = abs(side);
		vec3 n = a.x > a.y && a.x > a.z ? vec3(1.0, 0.0, 0.0) : (a.y > a.z ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0));
		vec3 up = abs(dot(n, along)) > 0.5 ? along.yzx : along;
		uv = vec2(dot(spot, abs(cross(n, up))), dot(spot, up)) * repeats;
	}
	vec3 color = texture(color_map, uv).rgb * tint;
	float rough = texture(rough_map, uv).g;
	float fine = texture(grain_map, planar * 4.1).r;
	if (surface_kind == 0) {
		float grain = texture(grain_map, point.xz * 3.7).r;
		float rim = stain(point.xz - vec2(-0.808, -1.66), 0.035, grain);
		rim += 0.45 * stain(point.xz - vec2(-0.816, -1.657), 0.036, grain);
		float scuff = smoothstep(-0.709, -0.68, point.x) * (0.3 + fine);
		float scratch = smoothstep(0.71, 0.86, texture(grain_map, point.xz * vec2(2.1, 18.0)).r);
		float patina = max(facing.y, 0.0) * (1.0 - smoothstep(-1.4, -1.21, point.x));
		color *= mix(vec3(1.0), vec3(0.44, 0.19, 0.09), clamp(rim, 0.0, 1.0));
		color = mix(color, vec3(0.46, 0.29, 0.14), scuff * 0.48 + scratch * 0.18);
		color = mix(color, vec3(0.38, 0.32, 0.27), patina * grain * 0.16);
		rough += 0.22 * rim + patina * 0.2 - scuff * 0.28;
	} else if (surface_kind == 3 || surface_kind == 4) {
		vec3 turned = abs(side);
		vec2 flat_spot = turned.x > turned.y && turned.x > turned.z ? spot.zy : (turned.y > turned.z ? spot.xz : spot.xy);
		float broad = texture(grain_map, flat_spot * 0.9).r;
		float marks = texture(grain_map, flat_spot * 5.3).r;
		float scratch = smoothstep(0.7, 0.84, texture(grain_map, flat_spot * vec2(1.9, 21.0)).r);
		float worn = edge(VERTEX, normalize(NORMAL)) * smoothstep(0.34, 0.6, marks);
		float dust = smoothstep(0.8, 0.98, normalize(facing).y) * (0.4 + broad);
		color *= 0.86 + 0.28 * broad;
		color = mix(color, vec3(0.5, 0.35, 0.2), worn * 0.75 + scratch * 0.14);
		color = mix(color, vec3(0.4, 0.36, 0.3), dust * 0.12);
		float hands = handled.w > 0.0 ? (1.0 - smoothstep(0.35, 1.0, distance(local, handled.xyz) / handled.w)) * (0.35 + marks) : 0.0;
		color *= 1.0 - hands * 0.34;
		rough += (broad - 0.5) * 0.24 + worn * 0.18 + dust * 0.12 - hands * 0.16;
	} else if (surface_kind == 1) {
		float track = length((point.xz - vec2(-0.25, -1.12)) * vec2(0.83, 1.0));
		float wear = 1.0 - smoothstep(0.29, 0.57, track + 0.08 * fine);
		// Pile leans different ways where feet and the vacuum have been.
		float lean = texture(grain_map, point.xz * 0.31 + 0.17).r;
		float lane = texture(grain_map, point.xz * vec2(1.35, 0.12) + 0.61).r;
		color *= 0.98 + 0.16 * smoothstep(0.25, 0.75, lean) + 0.06 * smoothstep(0.35, 0.65, lane);
		color *= 1.0 + wear * (0.2 + fine * 0.3);
		rough -= wear * 0.13;
	} else {
		// Long sideways rubs from shoes and furniture, over a soft line of dirt by the skirting.
		float rub = smoothstep(0.66, 0.86, texture(grain_map, planar * vec2(0.9, 9.0)).r);
		float low = 1.0 - smoothstep(0.09, 0.34, point.y);
		float broad = texture(grain_map, planar * 0.43).r;
		float scuff = low * (0.3 * rub + 0.28 * low * broad);
		float touch = 1.0 - smoothstep(0.045, 0.16, distance(point, vec3(0.3, 1.14, 2.0)));
		color *= 1.0 - scuff * 0.35 - touch * fine * 0.38;
	}
	ALBEDO = color;
	ROUGHNESS = clamp(rough, 0.12, 1.0);
	vec3 bump = texture(normal_map, uv).rgb;
	NORMAL_MAP = wood ? bump.yxz : bump;
	NORMAL_MAP_DEPTH = strength;
}
