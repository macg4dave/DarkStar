shader_type spatial;
// Recolours the blue board of the ring binder. Its label, pages and metal keep their own colour.
uniform sampler2D color_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_map : filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color;
// Linear brightness of the plain blue board in the texture.
const float BOARD = 0.07;

void fragment() {
	vec3 color = texture(color_map, UV).rgb;
	float board = smoothstep(0.45, 0.7, (color.b - color.r) / max(color.b, 0.001));
	float shade = dot(color, vec3(0.2126, 0.7152, 0.0722)) / BOARD;
	ALBEDO = mix(color, tint * clamp(shade, 0.3, 1.7), board);
	ROUGHNESS = texture(rough_map, UV).g;
	NORMAL_MAP = texture(normal_map, UV).rgb;
}
