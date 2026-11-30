shader_type spatial;
// The arcade cabinet's resin shell (the body: sides, top, control deck, lower
// shell): its finish's colour (CandyCabinet.FINISHES) times the baked occlusion
// in vertex colour, and the room's reflection (include/cab_room.gdshaderinc).
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;
#include "res://shaders/include/cab_room.gdshaderinc"

uniform vec3 body_colour : source_color = vec3(0.8756, 0.8703, 0.8489);
uniform float roughness = 0.22;

void fragment() {
	ALBEDO = body_colour * COLOR.rgb;
	// Specular anti-aliasing, as cab_solid.
	vec3 turn = fwidth(NORMAL);
	float rough = sqrt(clamp(roughness * roughness + min(2.0 * dot(turn, turn), 0.2), 0.0, 1.0));
	ROUGHNESS = rough;
	EMISSION = room_reflected(INV_VIEW_MATRIX, VIEW, NORMAL, rough, ALBEDO, 0.0);
}
