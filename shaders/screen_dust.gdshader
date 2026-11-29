shader_type spatial;
// Dust drifting in the screen's light, only visible in a dark room. Each speck
// is a camera-facing quad whose place comes from its vertex colour (a fixed
// random seed) and the time; it settles slowly and wanders a little. Lit by the
// picture's left/right colours, brighter near the glass. Additive and tiny.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 box_position = vec3(-0.7, -0.5, 0.1);
uniform vec3 box_size = vec3(1.4, 1.0, 1.5);
// The screen's centre and half size, in the same coordinates.
uniform vec3 screen_centre = vec3(0.0, 0.035, 0.06);
uniform vec2 screen_half = vec2(0.66, 0.495);
uniform vec3 left_colour = vec3(0.0);
uniform vec3 right_colour = vec3(0.0);
uniform float strength = 0.0;
// 0 holds the dust still (Reduced animation).
uniform float motion = 1.0;
uniform float speck_size = 0.02;
varying vec3 speck_local;

void vertex() {
	vec4 seed = COLOR;
	float t = TIME * motion;
	vec3 p = box_position + seed.rgb * box_size;
	// Settle slowly, wrapping back to the top; wander side to side.
	p.y = box_position.y + fract(seed.g - t * (0.004 + seed.a * 0.006)) * box_size.y;
	p.x += sin(t * 0.19 + seed.a * 23.0) * 0.05;
	p.z += cos(t * 0.13 + seed.r * 17.0) * 0.05;
	speck_local = p;
	vec4 centre = MODELVIEW_MATRIX * vec4(p, 1.0);
	float size = speck_size * (0.6 + seed.b * 0.8);
	centre.xy += (UV - 0.5) * size;
	POSITION = PROJECTION_MATRIX * centre;
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float speck = pow(max(1.0 - d, 0.0), 2.0);
	// Light falls off with distance from the glass, and outside the screen's
	// beam, which widens as it leaves the tube: no specks lit in the dark above.
	float distance_out = max(speck_local.z - screen_centre.z, 0.0);
	float lit = 1.0 / (1.0 + distance_out * distance_out * 3.0);
	vec2 beside = max(abs(speck_local.xy - screen_centre.xy) - screen_half, vec2(0.0));
	lit *= 1.0 - smoothstep(0.0, 0.08 + distance_out * 0.25, length(beside));
	vec3 colour = mix(left_colour, right_colour, smoothstep(-screen_half.x, screen_half.x, speck_local.x - screen_centre.x));
	// Seen against the light, dust scatters it forwards: brighter than its albedo.
	ALBEDO = colour * speck * lit * strength * 2.5;
}
