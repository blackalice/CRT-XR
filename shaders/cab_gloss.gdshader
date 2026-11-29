shader_type spatial;
// The arcade cabinet's glossy printed and resin surfaces: a pass drawn over
// their own (StandardMaterial3D next_pass) adding what the room reflects in
// them (include/cab_reflection.gdshaderinc). Additive, so black adds nothing.
// `mask` is the print's own art: its clear parts show the body beneath, which
// has its own gloss.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://shaders/include/cab_reflection.gdshaderinc"

uniform float roughness = 0.2;
uniform sampler2D mask : hint_default_white, filter_linear_mipmap, repeat_enable;
varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_position);
	vec3 normal = normalize(world_normal) * (FRONT_FACING ? 1.0 : -1.0);
	ALBEDO = cab_reflection(world_position, view, normal, roughness, vec3(1.0), 0.0) * texture(mask, UV).a;
}
