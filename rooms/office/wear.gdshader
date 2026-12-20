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

// Share of a pixel covered by a line this wide, so thin lines fade instead of flickering.
float line(float away, float width) {
	float pixel = max(fwidth(away), 1e-5);
	float reach = max(width, pixel);
	return (1.0 - smoothstep(reach * 0.5, reach, abs(away))) * min(1.0, width / pixel);
}

// A hairline crack that wanders from one point to another.
float crack(vec2 pos, vec2 from, vec2 to, float seed) {
	float span = distance(from, to);
	vec2 way = (to - from) / span;
	float run = dot(pos - from, way);
	float wander = (texture(grain_map, vec2(run * 0.55, seed)).r - 0.5) * 0.3
			+ (texture(grain_map, vec2(run * 4.7, seed + 0.3)).r - 0.5) * 0.035;
	float away = dot(pos - from, vec2(-way.y, way.x)) - wander;
	return line(away, 0.0016) * step(0.0, run) * (1.0 - smoothstep(span * 0.6, span, run));
}

// Inside of an upright rectangle: 1 well inside, 0 outside.
float inside(vec2 pos, vec2 middle, vec2 half_size, float soft) {
	vec2 over = abs(pos - middle) - half_size;
	return 1.0 - smoothstep(-soft, soft, max(over.x, over.y));
}

void fragment() {
	vec2 planar = surface_kind == 1 || abs(facing.y) > 0.5 ? point.xz : vec2(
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
	float smoothed = 0.0;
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
		// The walk from the door to the chair, trodden flat and greyer than the edges.
		vec2 walk = vec2(-0.95, -2.75);
		float along_walk = clamp(dot(point.xz - vec2(0.85, 1.9), walk) / dot(walk, walk), 0.0, 1.0);
		float off_walk = distance(point.xz, vec2(0.85, 1.9) + walk * along_walk) + (lean - 0.5) * 0.5;
		float trodden = max(wear, 0.75 * (1.0 - smoothstep(0.1, 0.55, off_walk)));
		float grey = dot(color, vec3(0.3, 0.5, 0.2));
		color = mix(color, vec3(1.22, 1.12, 0.98) * grey, trodden * (0.4 + 0.3 * fine));
		color *= 1.0 + trodden * (0.12 + fine * 0.22);
		// Dust the vacuum never reaches, along the skirting.
		vec2 wall = vec2(1.5, 2.0) - abs(point.xz);
		float dust = 1.0 - smoothstep(0.015, 0.1, min(wall.x, wall.y) - 0.05 * fine);
		color = mix(color, vec3(0.2, 0.185, 0.165), dust * 0.3);
		rough -= trodden * 0.13;
	} else if (surface_kind == 5) {
		float broad = texture(grain_map, planar * 0.37 + 0.2).r;
		float lap = texture(grain_map, planar * vec2(0.16, 1.9)).r;
		// Painted over many times, so most of the cloudiness of bare plaster is hidden.
		color = mix(color, textureLod(color_map, uv, 12.0).rgb * tint, 0.75);
		color *= 0.96 + 0.04 * broad + 0.03 * lap;
		// Joints between the plasterboards, filled long ago and showing through in places.
		float joint = line(planar.y - 0.62, 0.002) + line(planar.y + 0.58, 0.002);
		joint *= smoothstep(0.42, 0.62, texture(grain_map, planar * vec2(0.8, 0.02) + 0.4).r);
		float split = crack(planar, vec2(-1.5, -1.25), vec2(-0.1, -0.35), 0.13)
				+ 0.8 * crack(planar, vec2(-0.95, -0.86), vec2(-0.55, -1.6), 0.71);
		// An old leak by the window wall: a tide mark, paler inside.
		vec2 leak = (planar - vec2(0.98, -1.72)) * vec2(1.0, 1.35);
		float reach = length(leak) + (texture(grain_map, planar * 0.3 + 0.4).r - 0.5) * 0.3
				+ (texture(grain_map, planar * 1.7).r - 0.5) * 0.14;
		float faded = smoothstep(0.3, 0.65, texture(grain_map, planar * 0.8 + 0.7).r);
		float tide = smoothstep(0.17, 0.262, reach) * (1.0 - smoothstep(0.262, 0.275, reach));
		float second = smoothstep(0.1, 0.165, reach) * (1.0 - smoothstep(0.165, 0.173, reach));
		color *= mix(vec3(1.0), vec3(0.82, 0.68, 0.47), clamp(tide * 0.5 + second * 0.25, 0.0, 1.0) * faded);
		color *= mix(vec3(1.0), vec3(0.98, 0.96, 0.91), 1.0 - smoothstep(0.08, 0.27, reach));
		// Dust gathers where the ceiling meets the walls.
		vec2 wall = vec2(1.5, 2.0) - abs(planar);
		float corner = 1.0 - smoothstep(0.0, 0.07, min(wall.x, wall.y) - 0.03 * fine);
		color *= 1.0 - 0.13 * corner - 0.14 * joint - 0.5 * clamp(split, 0.0, 1.0);
	} else {
		// Lengths of paper, each a shade apart. Their joints show in places.
		bool side_wall = abs(facing.x) > 0.5;
		float strip = (planar.x + (side_wall ? 0.11 : 0.27)) / 0.53;
		float from_joint = (fract(strip + 0.5) - 0.5) * 0.53;
		float shade = fract(sin(floor(strip) * 12.99 + (side_wall ? 3.1 : 7.7) + sign(point.x + point.z)) * 437.5);
		float shows = smoothstep(0.36, 0.6, texture(grain_map, vec2(floor(strip) * 0.37, point.y * 0.6)).r)
				* (1.0 - step(0.5, abs(facing.y)));
		color *= 0.985 + 0.03 * shade;
		color *= 1.0 - line(from_joint, 0.001) * 0.26 * shows;
		color *= 1.0 + (1.0 - smoothstep(0.001, 0.006, abs(from_joint - 0.004))) * 0.05 * shows;
		if (!side_wall && point.z > 0.0) {
			// A picture hung here for years. The paper behind it kept its colour.
			vec2 hung = vec2(-0.66, 1.52);
			float covered = inside(point.xy, hung, vec2(0.21, 0.155), 0.011);
			float rim = inside(point.xy, hung, vec2(0.222, 0.167), 0.012) - covered;
			color *= mix(vec3(1.0), vec3(1.018, 1.015, 1.0), covered);
			color *= 1.0 - 0.06 * max(rim, 0.0) * (0.5 + fine);
			float nail = distance(point.xy, hung + vec2(0.004, 0.118));
			color *= 1.0 - 0.8 * (1.0 - smoothstep(0.0012, 0.0024, nail));
			// Soot from warm air rising off the top edge.
			color *= 1.0 - 0.05 * inside(point.xy, hung + vec2(0.0, 0.2), vec2(0.17, 0.03), 0.03);
		} else if (side_wall && point.x > 0.0) {
			// Two screw holes filled and touched in with paint that does not quite match.
			vec2 pos = point.zy;
			float ragged = (texture(grain_map, pos * 2.7).r - 0.5) * 0.034;
			float filled = min(distance(pos, vec2(1.18, 1.47)), distance(pos, vec2(1.49, 1.475))) + ragged;
			float patch = 1.0 - smoothstep(0.026, 0.031, filled);
			color *= mix(vec3(1.0), vec3(1.05, 1.06, 1.07), patch);
			rough -= 0.16 * patch;
			smoothed = patch;
			// Marks at the height of a chair back, where furniture has rubbed past.
			float swipe = smoothstep(0.45, 0.8, texture(grain_map, pos * vec2(0.35, 5.0) + 0.3).r);
			color *= 1.0 - 0.12 * swipe * inside(pos, vec2(1.2, 0.74), vec2(0.24, 0.03), 0.07) * (0.4 + fine);
		}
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
	NORMAL_MAP_DEPTH = strength * (1.0 - 0.75 * smoothed);
}
