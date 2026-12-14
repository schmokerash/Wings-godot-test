// Ground: baked colours (quays, parks, streets, fields, river bed) with the city's two detail textures on top:
// its base ground (paving, grass, desert...) and, weighted by the colour's alpha, park or forest.
shader_type spatial;
render_mode diffuse_lambert;
uniform sampler2D paving : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D park : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// the city's street surface, shown where the street mask (painted with the ground map) says paving
uniform sampler2D street : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D street_mask : hint_default_black, filter_linear, repeat_disable;
uniform vec3 tile_m = vec3(22.0, 22.0, 16.0);   // metres per tile: base/country, street, park
// the painted ground map over the flight corridor (tools/ground_paint.py); rect = x0, z0, width, depth in metres
uniform sampler2D ground_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 ground_rect = vec4(0.0, 0.0, 0.0, 0.0);
varying vec3 wp;
varying float pk;
varying vec3 vc;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	pk = UV.x;
	vc = COLOR.rgb;
}
void fragment() {
	vec3 base = pow(vc, vec3(2.2));
	float pkw = pk;
	float mapw = 0.0;
	if (ground_rect.z > 0.0) {
		vec2 guv = (wp.xz - ground_rect.xy) / ground_rect.zw;
		vec2 e = min(guv, 1.0 - guv);
		mapw = smoothstep(0.0, 0.04, min(e.x, e.y));
		if (mapw > 0.0) {
			base = mix(base, texture(ground_map, guv).rgb, mapw);
		}
	}
	vec3 pv = texture(paving, wp.xz / tile_m.x).rgb;
	vec3 pr = texture(park, wp.xz / tile_m.z).rgb;
	vec3 det = mix(pv, pr, clamp(pkw, 0.0, 1.0));
	if (mapw > 0.0) {
		vec2 guv = (wp.xz - ground_rect.xy) / ground_rect.zw;
		float sw = texture(street_mask, guv).r * mapw;
		if (sw > 0.003) {
			det = mix(det, texture(street, wp.xz / tile_m.y).rgb, sw);
		}
	}
	float l = max(0.08, dot(det, vec3(0.3333)));
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float keep = 1.0 - smoothstep(600.0, 2200.0, dist) * 0.6;
	// the painted map carries its own pattern, so the tiled detail texture only adds grain up close
	// the painted ground runs light; a touch darker so the city, not the pavement, carries the picture
	ALBEDO = base * mix(vec3(1.0), det / l, mix(0.55, 0.3, mapw) * keep) * 0.72;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
