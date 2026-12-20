shader_type spatial;
render_mode world_vertex_coords, cull_disabled;
// Plants outside the window, moved by a light evening breeze.
uniform sampler2D color_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
// Metres that a point four metres up leans in a gust.
uniform float lean = 0.09;
// Metres that a leaf trembles. Wood keeps 0.
uniform float flutter = 0.0;
uniform vec3 glow_through : source_color = vec3(0.0);

void vertex() {
	float height = max(VERTEX.y - NODE_POSITION_WORLD.y, 0.0);
	vec2 place = NODE_POSITION_WORLD.xz;
	// Gusts travel down the street. The slow part makes the breeze come and go.
	float phase = place.x * 0.35 + place.y * 0.2;
	float gust = 0.55 + 0.45 * sin(TIME * 0.23 - phase * 0.4);
	float bend = gust * (0.6 + 0.4 * sin(TIME * 1.3 - phase)) * pow(height / 4.0, 1.6) * lean;
	VERTEX.x += bend;
	VERTEX.z += bend * 0.35 * sin(TIME * 0.9 + phase);
	// Neighbouring points move together, so leaves keep their shape.
	vec3 wave = VERTEX * 5.0 + vec3(TIME * 2.6, TIME * 2.1, TIME * 3.1);
	VERTEX += sin(wave.yzx) * flutter * gust * min(height, 1.0);
	UV = UV * uv_scale.xy + uv_offset.xy;
}

void fragment() {
	ALBEDO = texture(color_map, UV).rgb;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	ROUGHNESS = texture(rough_map, UV).g;
	SPECULAR = 0.3;
	BACKLIGHT = glow_through;
}
