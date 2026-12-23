shader_type fog;
// The air of the room: thin haze with slow wisps. It has no light of its own, so it shows only where
// a lamp, the screen or the window lights it, and shadows cut through it.

uniform sampler3D wisps : repeat_enable, filter_linear;
uniform vec3 tint : source_color = vec3(0.9, 0.88, 0.84);
uniform float thickness = 0.04;
// How far the haze gathers into wisps. 0 is even.
uniform float gather : hint_range(0.0, 1.0) = 1.0;
uniform float edge = 0.12;
// Between the chair and the monitor the air stays clear, so that nothing veils the screen.
uniform vec3 clear_at = vec3(-0.62, 1.05, -1.12);
uniform vec2 clear_reach = vec2(0.3, 0.7);

void fog() {
	// Warm air rises, and a slower, larger swirl bends it.
	vec3 at = WORLD_POSITION;
	vec3 bend = vec3(
			texture(wisps, at * 0.31 + vec3(0.0, -TIME * 0.004, 0.0)).r,
			texture(wisps, at * 0.31 + vec3(0.37, -TIME * 0.003, 0.61)).r,
			texture(wisps, at * 0.31 + vec3(0.73, -TIME * 0.004, 0.19)).r) - 0.5;
	vec3 flow = at * vec3(0.8, 0.5, 0.8) + bend * 0.55 + vec3(TIME * 0.003, -TIME * 0.01, 0.0);
	float wisp = smoothstep(0.32, 0.72, texture(wisps, flow).r);
	DENSITY = thickness * mix(1.0, wisp * 2.0, gather) * smoothstep(0.0, edge, -SDF)
			* smoothstep(clear_reach.x, clear_reach.y, distance(at, clear_at));
	ALBEDO = tint;
}
