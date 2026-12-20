shader_type spatial;
// Millimetre-scale beads on the two panes. No screen copy or full-screen pass.
varying vec2 pane;

void vertex() {
	pane = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xy;
}

vec3 seed(vec2 id) {
	vec3 p = fract(id.xyx * vec3(0.1031, 0.11369, 0.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.xxy + p.yzz) * p.zyx);
}

void fragment() {
	vec2 cell = pane * vec2(48.0, 40.0);
	vec3 random = seed(floor(cell));
	vec2 bead = fract(cell) - (0.2 + 0.6 * random.xy);
	float aa = max(fwidth(cell.x), fwidth(cell.y));
	float radius = 0.035 + 0.11 * random.z * random.z;
	float wet = 1.0 - smoothstep(radius - aa * 0.4, radius + aa * 0.4, length(bead));
	// Each narrow track carries an occasional larger drop and a thinning wake.
	vec2 track = pane * vec2(13.0, 2.0);
	vec3 lane = seed(vec2(floor(track.x), 7.0));
	float phase = TIME * (0.08 + 0.14 * lane.z) + lane.y;
	float x = fract(track.x) - (0.18 + 0.64 * lane.x + 0.011 * sin(pane.y * 71.0));
	float y = fract(track.y + phase + 0.08 * sin(phase * TAU) + 0.1) - 0.1;
	vec2 drop = vec2(x * 18.0, y * 62.0);
	float flow = 1.0 - smoothstep(0.62, 1.1 + aa, length(drop));
	float wake = (1.0 - smoothstep(0.0, 0.022 + aa * 0.2, abs(x))) *
			smoothstep(0.0, 0.015, y) * (1.0 - smoothstep(0.02, 0.35, y));
	float fade = 1.0 - smoothstep(0.17, 0.55, aa);
	float water = max(wet, max(flow, wake * 0.38)) * fade;
	vec2 slope = mix(bead / radius, drop, flow);
	NORMAL_MAP = vec3(0.5 + 0.35 * clamp(slope, vec2(-1.0), vec2(1.0)) * water, 1.0);
	ALBEDO = vec3(0.12, 0.18, 0.23);
	EMISSION = vec3(0.32, 0.39, 0.46) * water * smoothstep(0.1, 0.68, -slope.y);
	ROUGHNESS = 0.06;
	SPECULAR = 0.6;
	ALPHA = 0.05 + water * 0.55;
}
