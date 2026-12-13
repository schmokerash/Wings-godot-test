// Cutscene portrait: a circle with a double gold rim (HD #csPortrait: 3 px double border, round).
shader_type canvas_item;
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float d = length(q);
	vec4 c = texture(TEXTURE, UV);
	vec3 gold = vec3(0.788, 0.647, 0.290);
	vec3 dark = vec3(0.071, 0.047, 0.031);
	vec3 col = c.rgb;
	if (d > 0.955) col = gold;
	else if (d > 0.935) col = dark;
	else if (d > 0.91) col = gold;
	COLOR = vec4(col, 1.0 - smoothstep(0.985, 1.0, d));
}
