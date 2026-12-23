shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, shadows_disabled;
// The far side of the thing, grown by a few pixels, so that only its edge shows behind it.
uniform vec4 tint : source_color = vec4(1.0);
uniform float pixels = 1.5;

void vertex() {
	vec4 spot = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec2 out_way = (PROJECTION_MATRIX * vec4(MODELVIEW_NORMAL_MATRIX * NORMAL, 0.0)).xy;
	float size = length(out_way);
	if (size > 0.0001) {
		spot.xy += out_way / size * pixels * 2.0 / VIEWPORT_SIZE * spot.w;
	}
	POSITION = spot;
}

void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
