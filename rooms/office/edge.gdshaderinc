// How sharply the surface bends, so rounded edges stand out from flat faces. Fades with distance.
float edge(vec3 place, vec3 normal) {
	float pixel = max(length(dFdx(place)), length(dFdy(place)));
	float bend = max(length(dFdx(normal)), length(dFdy(normal))) / max(pixel, 1e-6);
	return smoothstep(120.0, 320.0, bend) * (1.0 - smoothstep(0.0012, 0.004, pixel));
}
