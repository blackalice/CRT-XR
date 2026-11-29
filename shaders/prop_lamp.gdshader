shader_type spatial;
// The table lamp: a dark brass foot and stem (vertex colour r = 0) and a cream
// fabric shade (r = 1) that glows when the lamp is on: brightly inside, softly
// through the fabric outside, brightest towards its open bottom.
render_mode cull_disabled;

uniform float glow = 0.0;
uniform vec3 glow_colour : source_color = vec3(1.0, 0.8, 0.55);
varying float part;
varying float height;

void vertex() {
	part = COLOR.r;
	height = UV.y;
}

void fragment() {
	if (part > 0.5) {
		ALBEDO = vec3(0.62, 0.55, 0.43);
		ROUGHNESS = 0.95;
		SPECULAR = 0.1;
		// 0 at the shade's top rim, 1 at its bottom rim (UV.y runs 0.59..1.0).
		float down = clamp((1.0 - height) / 0.41, 0.0, 1.0);
		float through = mix(0.55, 1.0, down);
		EMISSION = glow_colour * glow * (FRONT_FACING ? 0.32 * through : 1.1 * through);
	} else {
		ALBEDO = vec3(0.24, 0.17, 0.08);
		METALLIC = 0.8;
		ROUGHNESS = 0.38;
	}
}
