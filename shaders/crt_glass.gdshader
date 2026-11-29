shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform float reflection_strength : hint_range(0.0, 0.4) = 0.12;
// What the room puts in the glass (CRTWorld._apply_lighting): the window (0 at
// night or with the lights off, up by day), the ceiling's sheen and the glass
// edge's general sheen follow how lit the room is; the lamp is a warm glint in
// its own direction and colour.
uniform float window_light = 1.0;
uniform float ceiling_light = 1.0;
uniform float room_light = 1.0;
uniform vec3 window_colour = vec3(0.73, 0.84, 1.0);
uniform vec3 lamp_glint = vec3(0.0);
uniform vec3 lamp_direction = vec3(-0.5, 0.6, 0.6);
// Rain running down the window (rain room sounds), and a lightning flash.
uniform float rain = 0.0;
uniform float lightning = 0.0;
// 0 holds the rain still (Reduced animation).
uniform float motion = 1.0;
varying vec3 surface_world;
varying vec3 normal_world;

float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }

void vertex() {
	surface_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	normal_world = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 view = normalize(CAMERA_POSITION_WORLD - surface_world);
	vec3 normal = normalize(normal_world);
	vec3 reflected = reflect(-view, normal);
	// Procedural room-light reflections fixed in world directions, shared by both eyes.
	float panel = (1.0 - smoothstep(0.15, 0.23, abs(reflected.x + 0.42)))
		* (1.0 - smoothstep(0.20, 0.30, abs(reflected.y - 0.38)))
		* smoothstep(0.2, 0.7, reflected.z);
	// Window mullions remove reflected light, never darken the game underneath.
	// Soft, pixel-filtered gaps remain stable as the head moves or the TV shrinks.
	vec2 window_offset = reflected.xy - vec2(-0.42, 0.38);
	vec2 gap_softness = max(fwidth(window_offset), vec2(0.006));
	vec2 panes = smoothstep(vec2(0.009), vec2(0.009) + gap_softness * 2.0, abs(window_offset));
	panel *= panes.x * panes.y;
	if (rain > 0.001) {
		// Drops running down the pane: thin columns, each with its own pace,
		// that break up the window's light behind a bright bead.
		float column = floor(window_offset.x * 90.0);
		float across = fract(window_offset.x * 90.0);
		float pace = 0.25 + hash(column) * 0.5;
		float along = fract(-window_offset.y * 2.5 + TIME * motion * pace + hash(column + 7.0));
		float trail = smoothstep(0.35, 0.5, across) * smoothstep(0.65, 0.5, across) * smoothstep(0.0, 0.6, along) * step(0.45, hash(column + 3.0));
		float bead = smoothstep(0.9, 0.97, along) * smoothstep(0.2, 0.5, across) * smoothstep(0.8, 0.5, across);
		panel *= 1.0 - rain * trail * 0.6;
		panel += panel * rain * bead * 1.5;
	}
	float window = window_light + lightning * 4.0;
	float ceiling = pow(max(dot(reflected, normalize(vec3(0.3, 0.8, 0.5))), 0.0), 32.0);
	float glint = pow(max(dot(reflected, normalize(lamp_direction)), 0.0), 220.0);
	float fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(view, normal), 0.0), 5.0);
	float rim = smoothstep(0.87, 1.0, max(abs(UV.x * 2.0 - 1.0), abs(UV.y * 2.0 - 1.0)));
	ALBEDO = window_colour * (panel * 0.48 * window + ceiling * 0.15 * ceiling_light + fresnel * (0.12 + rim * 0.5) * room_light)
		+ lamp_glint * glint * 0.9;
	ALPHA = reflection_strength;
}
