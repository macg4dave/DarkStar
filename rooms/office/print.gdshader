shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform vec3 contact;
varying vec3 offset;

void vertex() {
	offset = mat3(MODEL_MATRIX) * (VERTEX - contact);
}

void fragment() {
	// A simulated latent print at the last grip, scaled in metres.
	float r = length(offset * vec3(1.25, 1.0, 0.92)) * 100.0;
	float ridges = sin(r * 106.0 + 1.5 * sin(offset.x * 700.0));
	float detail = 1.0 - smoothstep(0.01, 0.04, fwidth(r));
	ALBEDO = vec3(0.16, 1.0, 0.76);
	ALPHA = (0.46 + 0.38 * detail * ridges) * (1.0 - smoothstep(0.62, 1.0, r));
}
