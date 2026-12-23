shader_type spatial;
// Progressive inkjet reveal: ink appears only on strips that have passed the printhead,
// and across the active strip following the head's horizontal sweep.

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic;
uniform vec3 paper_color : source_color = vec3(0.863, 0.847, 0.796);
uniform vec3 ink_color : source_color = vec3(0.910, 0.894, 0.847);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float strip_height : hint_range(0.0, 1.0) = 0.0286;
uniform float head_u : hint_range(0.0, 1.0) = 0.0;
// +1.0 sweeping toward +U, -1.0 sweeping toward -U, 0.0 when not sweeping a strip.
uniform float sweep_dir : hint_range(-1.0, 1.0) = 0.0;

void fragment() {
	bool printed = UV.y < progress;
	if (!printed && sweep_dir != 0.0 && UV.y < progress + strip_height) {
		printed = sweep_dir > 0.0 ? (UV.x <= head_u) : (UV.x >= head_u);
	}
	vec3 ink = texture(albedo_texture, UV).rgb * ink_color;
	ALBEDO = printed ? ink : paper_color;
	ROUGHNESS = 0.86;
}
