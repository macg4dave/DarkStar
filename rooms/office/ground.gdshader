shader_type spatial;
// Flat ground outside the window, mapped in metres from above. Large soft patches hide the repeats.
uniform sampler2D color_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color = vec3(1.0);
uniform float repeats = 1.0;
uniform float strength = 1.0;
// How far the brightness wanders from place to place.
uniform float uneven : hint_range(0.0, 1.0) = 0.3;
// Share of the surface still damp. Damp ground is darker and catches the street lamp.
uniform float damp : hint_range(0.0, 1.0) = 0.0;
// Grass blades shade each other, so a lawn hardly mirrors the sky.
uniform float shine : hint_range(0.0, 1.0) = 0.5;
// Turn the picture so that its upright runs along the street.
uniform bool along_street = false;
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	if (along_street) {
		TANGENT = vec3(0.0, 0.0, 1.0);
		BINORMAL = vec3(-1.0, 0.0, 0.0);
	} else {
		TANGENT = vec3(1.0, 0.0, 0.0);
		BINORMAL = vec3(0.0, 0.0, -1.0);
	}
}

void fragment() {
	vec2 uv = (along_street ? ground.yx : ground) * repeats;
	float broad = texture(noise, ground * 0.043).r;
	float fine = texture(noise, ground * 0.31 + 0.4).r;
	float patches = broad * 0.65 + fine * 0.35;
	float wet = damp * smoothstep(0.46, 0.72, broad * 0.9 + fine * 0.1);
	vec3 color = texture(color_map, uv).rgb * tint;
	color *= 1.0 + (patches - 0.5) * 2.0 * uneven;
	ALBEDO = color * mix(1.0, 0.5, wet);
	ROUGHNESS = mix(texture(rough_map, uv).g, 0.3, wet);
	SPECULAR = shine;
	NORMAL_MAP = texture(normal_map, uv).rgb;
	NORMAL_MAP_DEPTH = strength * (1.0 - 0.85 * wet);
}
