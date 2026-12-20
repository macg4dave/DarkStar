shader_type spatial;
// The face of a cathode ray tube: a glowing picture behind dark, glossy, slightly dirty glass.
// Scan lines and phosphor stripes fade out before they fall below a pixel, so text stays readable.

uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable, hint_default_black;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec2 lines = vec2(1024.0, 768.0);
uniform float brightness = 1.3;
// Part of the glass that the picture covers.
uniform vec2 span = vec2(0.955, 0.95);
// 0 is a cold tube, 1 a warm one.
uniform float power = 0.0;

void fragment() {
	vec2 at = (UV - 0.5) / span + 0.5;
	vec2 across = fwidth(at) * lines;
	vec2 texel = 1.0 / lines;
	// The beam is slightly wider than one picture element.
	vec3 beam = texture(picture, at, -0.8).rgb * 0.6;
	beam += texture(picture, at + vec2(texel.x * 0.6, 0.0), -0.8).rgb * 0.2;
	beam += texture(picture, at - vec2(texel.x * 0.6, 0.0), -0.8).rgb * 0.2;
	vec3 haze = textureLod(picture, at, 5.0).rgb;
	float row = 0.82 + 0.18 * cos(TAU * at.y * lines.y);
	beam *= mix(row, 0.9, smoothstep(0.25, 0.6, across.y));
	vec3 stripe = 0.8 + 0.2 * cos(TAU * (at.x * lines.x + vec3(0.0, 0.333, 0.667)));
	beam *= mix(stripe, vec3(0.9), smoothstep(0.2, 0.5, across.x));
	vec2 edge = abs(UV - 0.5) * 2.0;
	float inside = (1.0 - smoothstep(0.994, 1.004, abs(at.x - 0.5) * 2.0)) * (1.0 - smoothstep(0.994, 1.004, abs(at.y - 0.5) * 2.0));
	float falloff = 1.0 - 0.16 * dot(edge, edge) * 0.5;
	// Broad, faint cleaning marks. Tight blotches looked like camouflage on a dark tube.
	float smear = 0.45 * smoothstep(0.3, 1.0, texture(noise, UV * vec2(0.22, 0.45) + 0.2).r);
	// A thumbprint near the bezel. Fade the fine ridges before they alias.
	vec2 mark = (UV - vec2(0.915, 0.78)) * vec2(37.0, 21.0);
	float radius = length(mark + vec2(0.22 * mark.y, 0.0));
	float ridges = 1.0 - smoothstep(0.026, 0.09, fwidth(radius));
	smear += (1.0 - smoothstep(0.52, 1.0, radius)) * (0.33 + 0.18 * ridges * sin(radius * 54.0));
	ALBEDO = vec3(0.018, 0.02, 0.02) + smear * 0.012;
	EMISSION = (beam * inside * falloff + haze * 0.035) * brightness * power;
	ROUGHNESS = 0.16 + smear * 0.16;
	SPECULAR = 0.16;
}
