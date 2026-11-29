shader_type spatial;
// The neighbouring cabinets' screens and marquees, glowing in the dark beside
// yours: attract-mode colour (slow blocks of colour scrolling, scanlines) on the
// screen (vertex colour r = 0) and a lit marquee strip (r = 1). Unshaded and
// dim; they light nothing. Each cabinet's own seed (COLOR.g) keeps them apart.
render_mode unshaded, cull_disabled, shadows_disabled;

uniform float brightness = 0.6;
// 0 holds them still (Reduced animation).
uniform float motion = 1.0;

vec3 hue(float h) { return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void fragment() {
	float seed = COLOR.g * 10.0;
	float t = TIME * motion;
	vec3 colour;
	if (COLOR.r > 0.5) {
		// Marquee: a warm lit panel with a slow shimmer.
		colour = mix(vec3(1.0, 0.75, 0.45), hue(seed * 0.13 + 0.05), 0.35) * (0.85 + 0.15 * sin(t * 0.7 + seed));
	} else {
		// Attract mode: chunky blocks of colour drifting down, scanlines over them.
		vec2 grid = floor(vec2(UV.x * 12.0, UV.y * 9.0 + t * 1.5 + seed));
		float lit = step(0.55, hash(grid + seed));
		colour = hue(hash(grid * 0.37 + seed) * 0.8 + t * 0.03) * (0.25 + 0.75 * lit);
		colour *= 0.75 + 0.25 * sin(UV.y * 240.0 * 3.14159);
		colour *= 0.6 + 0.4 * step(0.5, fract(t * 0.25 + seed)); // scenes change
	}
	ALBEDO = colour * brightness;
}
