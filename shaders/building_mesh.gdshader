// Real buildings from OpenStreetMap (tools/osm_city.py, baked into meshes by tools/osm_to_res.gd):
// walls carry their facade coordinates in UV (metres along the wall, metres up from the base),
// UV2 = facade slice, roof slice; COLOR = tint, alpha 1 on roofs.
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://shaders/building_common.gdshaderinc"

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	fuv = UV;
	slice = ivec2(int(UV2.x + 0.5), int(UV2.y + 0.5));
	roof_only = COLOR.a > 0.5 ? 1 : 0;
	tint = COLOR.rgb;
}
