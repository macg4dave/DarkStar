shader_type spatial;
// A pearl light bulb. Off, it is milky frosted glass. On, the frosting spreads the filament's light:
// brightest where the glass faces the eye and in its round end, warmer and dimmer at the rim.

uniform vec3 tint : source_color = vec3(0.93, 0.91, 0.87);
uniform vec3 glow : source_color = vec3(1.0, 0.8, 0.55);
// Zero while the light is off.
uniform float energy = 0.0;
// Height in the model where the glass is roundest, which the filament lights most.
uniform float middle = 0.055;

varying float height;

void vertex() {
	height = VERTEX.y;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// The neck is narrow and further from the filament, so it stays dimmer.
	float body = 1.0 - smoothstep(0.0, 0.05, abs(height - middle));
	float spread = mix(0.25, 1.0, pow(facing, 1.6)) * mix(0.55, 1.0, body);
	ALBEDO = tint;
	ROUGHNESS = 0.3;
	SPECULAR = 0.45;
	// A little light under the frosting even at the rim, so the edge reads as glass.
	BACKLIGHT = tint * 0.3;
	EMISSION = mix(glow * 0.8, vec3(1.0, 0.93, 0.82), pow(facing, 3.0)) * energy * spread;
}
