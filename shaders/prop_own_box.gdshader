shader_type spatial;
// Your game's box, standing on the table: its front cover on the face towards
// you, the cover's average colour on the spine, edges and back. The box is
// sized from the console and the cover's shape (RoomExtras.box_size), so the
// cover fills its face. Vertex colour r is the kind: 0 cardboard, 0.5 plastic
// case, 1 CD jewel case.
varying flat float face;
varying flat float kind;
uniform sampler2D game_cover : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 game_cover_tint : source_color = vec3(0.1);
// Screen-authored art reads as glowing beside the dark props; keep it paper-like.
uniform float print_albedo : hint_range(0.0, 1.0) = 0.75;

void vertex() {
	face = UV2.x;
	kind = COLOR.r;
}

void fragment() {
	vec3 albedo = game_cover_tint * print_albedo * 0.7;
	float roughness = kind < 0.25 ? 0.72 : 0.3;
	float specular = kind < 0.25 ? 0.3 : 0.5;
	vec2 aa = fwidth(UV) * 0.75;
	if (face < 0.5) {
		// Plastic cases keep a thin rim around the printed insert.
		vec2 rim = kind < 0.25 ? vec2(0.0) : (kind < 0.75 ? vec2(0.035, 0.025) : vec2(0.05, 0.05));
		vec2 inside2 = smoothstep(rim - aa, rim + aa, UV) * (1.0 - smoothstep(1.0 - rim - aa, 1.0 - rim + aa, UV));
		vec2 insert_uv = (UV - rim) / (1.0 - rim * 2.0);
		vec3 art = texture(game_cover, clamp(insert_uv, 0.0, 1.0)).rgb * print_albedo;
		vec3 case_colour = kind < 0.75 ? vec3(0.03) : vec3(0.12, 0.13, 0.14);
		albedo = mix(case_colour, art, inside2.x * inside2.y);
	} else if (face < 1.5) {
		albedo = game_cover_tint * print_albedo * 0.45;
	} else if (face < 3.5) {
		// The spine (left as you face it) carries a darker band, like a printed title strip.
		float band = face > 2.5 ? smoothstep(0.08, 0.1, UV.y) * smoothstep(0.92, 0.9, UV.y) : 0.0;
		albedo = game_cover_tint * print_albedo * mix(0.75, 0.5, band);
	} else if (face > 4.5) {
		albedo = vec3(0.08);
	}
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	SPECULAR = specular;
}
