shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
// Laid over the materials of a thing that can be touched. Flat things show the fill.
uniform vec4 tint : source_color = vec4(1.0);
uniform float fill = 0.06;
uniform float rim = 0.35;

void fragment() {
	float edge = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.5);
	ALBEDO = tint.rgb;
	ALPHA = tint.a * clamp(fill + rim * edge, 0.0, 1.0);
}
