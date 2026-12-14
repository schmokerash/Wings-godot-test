// City buildings: facade and roof textures from two texture arrays (slice order in data/facades.json),
// mapped from each box's own corner so windows line up with the ground and the building edges.
// Instance custom data: r = facade slice, g = roof slice, b = 1 for pitched roofs (all roof, never wall).
// Instance colour tints the texture lightly.
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://shaders/building_common.gdshaderinc"

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// the normal matrix keeps squashed shapes right (a 12 m pitched roof only 1.6 m tall must still face up)
	wn = normalize(transpose(inverse(mat3(MODEL_MATRIX))) * NORMAL);
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	// unit box: x and z in -0.5..0.5, y in 0..1; walk round the faces so neighbouring faces don't mirror
	float u = abs(NORMAL.z) > 0.5 ? (VERTEX.x * sign(NORMAL.z) + 0.5) * sc.x : (-VERTEX.z * sign(NORMAL.x) + 0.5) * sc.z;
	fuv = vec2(u, VERTEX.y * sc.y);
	slice = ivec2(int(INSTANCE_CUSTOM.r + 0.5), int(INSTANCE_CUSTOM.g + 0.5));
	roof_only = INSTANCE_CUSTOM.b > 0.5 ? 1 : 0;
	tint = COLOR.rgb;
}
