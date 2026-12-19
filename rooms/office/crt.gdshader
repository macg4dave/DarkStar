shader_type spatial;
// The face of a cathode ray tube: a glowing picture behind dark, glossy, slightly dirty glass.
// Scan lines and phosphor stripes fade out before they fall below a pixel, so text stays readable.

uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec2 lines = vec2(1024.0, 768.0);
uniform float brightness = 1.3;

void fragment() {
	vec2 across = fwidth(UV) * lines;
	vec2 texel = 1.0 / lines;
	// The beam is slightly wider than one picture element.
	vec3 beam = texture(picture, UV, -0.8).rgb * 0.6;
	beam += texture(picture, UV + vec2(texel.x * 0.6, 0.0), -0.8).rgb * 0.2;
	beam += texture(picture, UV - vec2(texel.x * 0.6, 0.0), -0.8).rgb * 0.2;
	vec3 haze = textureLod(picture, UV, 5.0).rgb;
	float row = 0.82 + 0.18 * cos(TAU * UV.y * lines.y);
	beam *= mix(row, 0.9, smoothstep(0.25, 0.6, across.y));
	vec3 stripe = 0.8 + 0.2 * cos(TAU * (UV.x * lines.x + vec3(0.0, 0.333, 0.667)));
	beam *= mix(stripe, vec3(0.9), smoothstep(0.2, 0.5, across.x));
	vec2 edge = abs(UV - 0.5) * 2.0;
	float inside = (1.0 - smoothstep(0.955, 0.965, edge.x)) * (1.0 - smoothstep(0.95, 0.962, edge.y));
	float falloff = 1.0 - 0.16 * dot(edge, edge) * 0.5;
	float smear = smoothstep(0.5, 0.85, texture(noise, UV * vec2(0.9, 0.7) + 0.2).r);
	ALBEDO = vec3(0.018, 0.02, 0.02) + smear * 0.012;
	EMISSION = (beam * inside * falloff + haze * 0.035) * brightness;
	ROUGHNESS = 0.07 + smear * 0.22;
	SPECULAR = 0.5;
}
