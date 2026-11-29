shader_type spatial;
// The prepared arcade cabinet's plain-coloured parts in one surface
// (scripts/prepare-candy-cab.gd): colour in vertex colour, roughness and
// metalness in UV2, so dozens of source materials cost one draw.
// Every source material is double-sided; some parts (the smoked mask round the
// screen) face inwards, so culling back faces would hide them.
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = UV2.x;
	METALLIC = UV2.y;
}
