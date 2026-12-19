shader_type spatial;
// Recolours the teal cloth of the paperback. Its tan pages and rubbed corners keep their own colour.
uniform sampler2D color_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_map : filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color;
// Linear brightness of the plain cloth in the texture.
const float CLOTH = 0.062;

void fragment() {
	vec3 color = texture(color_map, UV).rgb;
	float cloth = smoothstep(-0.005, 0.02, color.b - color.r);
	float shade = dot(color, vec3(0.2126, 0.7152, 0.0722)) / CLOTH;
	ALBEDO = mix(color, tint * clamp(shade, 0.3, 1.7), cloth);
	ROUGHNESS = texture(rough_map, UV).g;
	NORMAL_MAP = texture(normal_map, UV).rgb;
}
