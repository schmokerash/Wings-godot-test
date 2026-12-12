// Plain coloured pieces (piers, roofs, the liner, boats, trees): colour from the instance, in sRGB.
shader_type spatial;
render_mode diffuse_lambert;
uniform float rough = 0.85;
varying vec3 c;
void vertex() { c = COLOR.rgb; }
void fragment() {
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = rough;
	SPECULAR = 0.25;
}
