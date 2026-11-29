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
// made shinier (plastic_roughness) and every part reflects the room
// (include/cab_reflection.gdshaderinc).
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;
#include "res://shaders/include/cab_reflection.gdshaderinc"

uniform float plastic_roughness = 0.6; // scales non-metal roughness
varying vec3 world_position;
varying vec3 world_normal;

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
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	float rough = UV2.y < 0.3 ? UV2.x * plastic_roughness : UV2.x;
	ROUGHNESS = rough;
	METALLIC = UV2.y;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_position);
	vec3 normal = normalize(world_normal) * (FRONT_FACING ? 1.0 : -1.0);
	EMISSION = cab_reflection(world_position, view, normal, rough, COLOR.rgb, UV2.y);
}
