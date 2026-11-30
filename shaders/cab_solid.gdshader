shader_type spatial;
// The prepared arcade cabinet's plain-coloured parts in one surface
// (scripts/prepare-candy-cab.gd): colour in vertex colour, roughness and
// metalness in UV2, so dozens of source materials cost one draw.
// Every source material is double-sided; some parts (the smoked mask round the
// screen) face inwards, so culling back faces would hide them.
//
// The control panel plays along: vertex colour alpha names a moving part
// (1-14 a button's dome and plunger, 20/21 a stick's shaft and ball; 0 the
// rest). Pressed buttons sink along `press`; sticks tilt about their pivot.
// CRTWorld.update_panel() sets these from the controller, only on change.
// Its plastics are glossy, as a real cabinet's: the source's dull plastics are
// made shinier (plastic_roughness); what they reflect is the room's own
// environment. UV.x is the baked ambient occlusion (prepare-candy-cab.gd).
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;
#include "res://shaders/include/cab_room.gdshaderinc"

uniform float plastic_roughness = 0.6; // scales non-metal roughness
// The cabinet's finish: parts painted the body's colour (vertex colour alpha
// 30, the coin doors) take body_colour when its alpha is set (Black).
uniform vec4 body_colour = vec4(0.0);
varying float body;
// ...but never below this: a near-mirror finish shows the model's long thin
// triangles as streaks in its highlights.
uniform float min_roughness = 0.12;

uniform int pressed = 0;            // bit (id - 1) per pressed button
uniform vec3 press = vec3(0.0, 1.0, 0.0);
uniform float press_depth = 0.009;  // metres, in the cabinet's own scale
uniform vec3 stick_pivot_1 = vec3(0.0);
uniform vec3 stick_pivot_2 = vec3(0.0);
uniform vec4 stick_turn_1 = vec4(1.0, 0.0, 0.0, 0.0); // axis xyz, angle w
uniform vec4 stick_turn_2 = vec4(1.0, 0.0, 0.0, 0.0);

vec3 turn(vec3 v, vec3 k, float angle) {
	float c = cos(angle), s = sin(angle);
	return v * c + cross(k, v) * s + k * dot(k, v) * (1.0 - c);
}

void vertex() {
	int id = int(round(COLOR.a * 255.0));
	body = id == 30 ? 1.0 : 0.0;
	if (id >= 1 && id <= 16) {
		if (((pressed >> (id - 1)) & 1) != 0) VERTEX -= press * press_depth;
	} else if (id == 20 || id == 21) {
		vec3 pivot = id == 20 ? stick_pivot_1 : stick_pivot_2;
		vec4 t = id == 20 ? stick_turn_1 : stick_turn_2;
		if (t.w != 0.0) {
			VERTEX = pivot + turn(VERTEX - pivot, t.xyz, t.w);
			NORMAL = turn(NORMAL, t.xyz, t.w);
		}
	}
}

void fragment() {
	vec3 paint = mix(COLOR.rgb, body_colour.rgb, body * body_colour.a);
	ALBEDO = paint * UV.x;
	float rough = UV2.y < 0.3 ? max(UV2.x * plastic_roughness, min(UV2.x, min_roughness)) : UV2.x;
	// Specular anti-aliasing: where the normal turns quickly across a pixel the
	// highlight is widened to match, so faceted curves don't streak or shimmer.
	vec3 turn = fwidth(NORMAL);
	ROUGHNESS = sqrt(clamp(rough * rough + min(2.0 * dot(turn, turn), 0.2), 0.0, 1.0));
	EMISSION = room_reflected(INV_VIEW_MATRIX, VIEW, NORMAL, ROUGHNESS, ALBEDO, METALLIC);
	METALLIC = UV2.y;
}
