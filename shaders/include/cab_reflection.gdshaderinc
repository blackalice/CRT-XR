// What the arcade cabinet's glossy plastics reflect: the room, procedurally, so
// it follows the room's lighting (CRTWorld._apply_lighting sets the globals) and
// costs no texture. Like the TV glass: a ceiling light's sheen, the window by
// day, the lamp's glint; and at the arcade, the neighbouring cabinets' glow
// either side. Blurred by roughness; Fresnel makes it strongest at grazing
// angles, as on real plastic. Directions are in world space.
global uniform float cab_ceiling_light;
global uniform float cab_room_light;
global uniform float cab_window_light;
global uniform vec3 cab_lamp_glint;
global uniform vec3 cab_lamp_position;
global uniform float cab_neighbour_glow;

// view: surface to camera; normal: facing the camera; metallic tints by albedo.
vec3 cab_reflection(vec3 world_position, vec3 view, vec3 normal, float roughness, vec3 albedo, float metallic) {
	vec3 r = reflect(-view, normal);
	float shine = clamp(1.0 - roughness, 0.0, 1.0);
	float spread = mix(0.5, 0.03, shine * shine);
	// A soft overhead sheen, and the ceiling's long strip lights running across
	// the room (what streaks along a cabinet's curved top and sides).
	float sky = smoothstep(-0.2, 0.9, r.y) * 0.3 * cab_room_light;
	float overhead = smoothstep(0.25, 0.6, r.y);
	float strips = 0.0;
	for (int k = 0; k < 2; k++) {
		float along = r.z / max(r.y, 0.2) - (float(k) * 1.6 - 0.4);
		strips += 1.0 - smoothstep(0.06, 0.06 + spread * 1.5, abs(along));
	}
	float ceiling = overhead * strips * 1.1 * cab_ceiling_light;
	// The window (behind the player, up and to the left), blurred with roughness.
	float window = (1.0 - smoothstep(0.17, 0.17 + spread, abs(r.x + 0.42)))
		* (1.0 - smoothstep(0.24, 0.24 + spread, abs(r.y - 0.38)))
		* smoothstep(0.2, 0.7, r.z) * 0.5 * cab_window_light;
	vec3 lamp_direction = normalize(cab_lamp_position - world_position);
	float glint = pow(max(dot(r, lamp_direction), 0.0), mix(12.0, 260.0, shine * shine));
	// The cabinets either side glowing in attract mode: each one's screen, a
	// bright block level with this one's, so it reads as a reflection, not a tint.
	float across = abs(r.x);
	float screen_block = (1.0 - smoothstep(0.12, 0.12 + spread, abs(across - 0.8)))
		* (1.0 - smoothstep(0.16, 0.16 + spread, abs(r.y - 0.08)));
	vec3 neighbours = (r.x < 0.0 ? vec3(0.95, 0.35, 0.75) : vec3(0.35, 0.75, 1.0)) * screen_block * 0.35 * cab_neighbour_glow;
	vec3 room = vec3(0.73, 0.84, 1.0) * (sky + ceiling + window) + cab_lamp_glint * glint * 0.8 + neighbours;
	float facing = max(dot(view, normal), 0.0);
	float fresnel = 0.04 + 0.96 * pow(1.0 - facing, 5.0);
	vec3 tint = mix(vec3(fresnel), albedo * mix(0.6, 1.0, fresnel), metallic);
	// A rough surface's reflection spreads thin. The gain lifts it to where a
	// glossy cabinet's reads against its own lit colour.
	return room * tint * mix(0.25, 1.0, shine) * 2.5;
}
