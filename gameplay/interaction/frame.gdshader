shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
// The edges of a unit box, the same width in pixels at any size. Marks controls and places that
// have no model of their own.
uniform vec4 tint : source_color = vec4(1.0);
uniform float fill = 0.06;
uniform float pixels = 1.5;
varying vec3 spot;

void vertex() {
	spot = VERTEX;
}

void fragment() {
	vec3 size = vec3(length(MODEL_MATRIX[0]), length(MODEL_MATRIX[1]), length(MODEL_MATRIX[2]));
	vec3 gap = (0.5 - abs(spot)) * size;
	// One of the three is zero on any face. The next one up is the distance to the edge.
	float low = min(gap.x, min(gap.y, gap.z));
	float high = max(gap.x, max(gap.y, gap.z));
	float edge = gap.x + gap.y + gap.z - low - high;
	float line = 1.0 - smoothstep(pixels - 0.5, pixels + 0.5, edge / max(fwidth(edge), 0.00001));
	ALBEDO = tint.rgb;
	ALPHA = tint.a * max(fill, line);
}
