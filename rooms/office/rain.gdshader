shader_type spatial;
// Lamps have a size, so their direct highlight on glass this smooth is a hard white disc that hangs
// over the street. window_mirror.gd draws what the panes reflect instead.
render_mode specular_disabled;
// Millimetre-scale beads on the two panes. No screen copy or full-screen pass.
varying vec2 pane;
uniform sampler2D mirror : filter_linear, repeat_disable, hint_default_black;
// 1 for a pane that swings. It shows the reflection probe, which serves every angle.
uniform float shine = 0.0;
// Upper right corner of the picture on the window, and its size, in metres.
uniform vec2 mirror_corner;
uniform vec2 mirror_size = vec2(1.0);
// Both faces of the glass reflect, about 4% each when seen straight on.
const float FACING = 0.08;

void vertex() {
	pane = VERTEX.xy;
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
	ALBEDO = mix(vec3(0.12, 0.18, 0.23), vec3(1.0), shine * (1.0 - water));
	EMISSION = vec3(0.32, 0.39, 0.46) * water * smoothstep(0.1, 0.68, -slope.y);
	ROUGHNESS = 0.06;
	SPECULAR = 0.0;
	METALLIC = shine * (1.0 - water);
	float share = FACING + (1.0 - FACING) * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
	ALPHA = mix(0.05, share, shine) + water * 0.55;
	// Blending scales what the glass gives off, and a reflection must not fade with it.
	EMISSION += texture(mirror, (mirror_corner - pane) / mirror_size).rgb * share / ALPHA;
}
