// Harbour water: two scrolling normal maps, low roughness so the sky reflects, a little sun glitter.
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec3 deep : source_color = vec3(0.24, 0.43, 0.53);
uniform vec3 shallow : source_color = vec3(0.30, 0.48, 0.52);
uniform vec3 sheen : source_color = vec3(0.0);   // night: the sky's glow on the water
uniform sampler2D n1 : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D n2 : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = wp.xz;
	vec3 a = texture(n1, uv / 70.0 + TIME * vec2(0.010, 0.006)).rgb;
	vec3 b = texture(n2, uv / 23.0 - TIME * vec2(0.012, 0.017)).rgb;
	NORMAL_MAP = normalize(mix(a, b, 0.5) * 2.0 - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.55;
	float d = length(wp - CAMERA_POSITION_WORLD);
	ALBEDO = mix(shallow, deep, smoothstep(30.0, 600.0, d));
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	EMISSION = sheen * (0.25 + fres);
	METALLIC = 0.0;
	ROUGHNESS = 0.14;
	SPECULAR = 0.5;
}
