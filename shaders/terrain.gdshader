// Ground: baked colours (quays, parks, streets, fields, river bed) with the city's two detail textures on top:
// its base ground (paving, grass, desert...) and, weighted by the colour's alpha, park or forest.
shader_type spatial;
render_mode diffuse_lambert;
uniform sampler2D paving : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D park : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wp;
varying float pk;
varying vec3 vc;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	pk = UV.x;
	vc = COLOR.rgb;
}
void fragment() {
	vec3 pv = texture(paving, wp.xz / 22.0).rgb;
	vec3 pr = texture(park, wp.xz / 16.0).rgb;
	vec3 det = mix(pv, pr, clamp(pk, 0.0, 1.0));
	float l = max(0.08, dot(det, vec3(0.3333)));
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float keep = 1.0 - smoothstep(600.0, 2200.0, dist) * 0.6;
	vec3 base = pow(vc, vec3(2.2));
	ALBEDO = base * mix(vec3(1.0), det / l, 0.55 * keep);
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
