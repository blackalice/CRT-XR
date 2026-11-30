// What the arcade cabinet's surfaces reflect: a photographed room (the CC0
// HDRI in assets/hdri), sampled here rather than set as the environment's sky,
// which the Compatibility renderer would also draw as the background. Blurred
// by roughness (the panorama's mipmaps), strongest at grazing angles (Fresnel),
// tinted by the surface for metals. room_reflection follows Arcade lights
// (CRTWorld._apply_arcade_lighting); 0 reflects nothing.
uniform sampler2D room_hdri : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float room_reflection = 0.0;

vec3 room_reflected(mat4 inv_view, vec3 view, vec3 normal, float roughness, vec3 albedo, float metallic) {
	if (room_reflection <= 0.0) return vec3(0.0);
	vec3 n = normalize((inv_view * vec4(normal, 0.0)).xyz);
	vec3 v = normalize((inv_view * vec4(view, 0.0)).xyz);
	vec3 r = reflect(-v, n);
	vec2 uv = vec2(atan(r.x, -r.z) / 6.2831853 + 0.5, acos(clamp(r.y, -1.0, 1.0)) / 3.1415927);
	vec3 room = textureLod(room_hdri, uv, roughness * 7.0).rgb;
	float facing = clamp(dot(n, v), 0.0, 1.0);
	float fresnel = 0.04 + 0.96 * pow(1.0 - facing, 5.0);
	vec3 tint = mix(vec3(fresnel), albedo * mix(0.5, 1.0, fresnel), metallic);
	return room * tint * room_reflection * (1.0 - 0.7 * roughness);
}
