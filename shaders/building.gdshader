// City buildings: facade textures on the walls, roof textures on top, mapped in world space
// (a port of the HD edition's cityMat). Instance custom data: r = facade (0 New York, 1 London brick),
// g = roof (0 flat tar, 1 slate). Instance colour tints the texture lightly.
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform sampler2D fac_ny : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fac_lon : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_flat : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D roof_slate : source_color, filter_linear_mipmap, repeat_enable;
uniform float far_fade = 0.0; // 1 on the far carpet: textures blend into the plain block colour with distance
uniform float night = 0.0;    // 1 at night: a share of the windows are lit

varying vec3 wp;
varying vec3 wn;
varying vec4 cust;
varying vec3 tint;

vec3 to_linear(vec3 c) { return pow(c, vec3(2.2)); }

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	cust = INSTANCE_CUSTOM;
	tint = COLOR.rgb;
}

void fragment() {
	vec3 n = normalize(wn);
	vec3 tc;
	float k;
	float lit = 0.0;
	if (abs(n.y) < 0.45) {
		vec2 hz = normalize(vec2(-n.z, n.x) + 1e-5);
		float sc = cust.r > 0.5 ? 10.0 : 14.4;
		vec2 uv = vec2(dot(wp.xz, hz), -wp.y) / sc;
		tc = cust.r > 0.5 ? texture(fac_lon, uv).rgb : texture(fac_ny, uv).rgb;
		k = 0.15;
		if (night > 0.0) {
			// windows are the dark parts of the facade; light about a quarter of them, warm or amber
			vec2 cell = floor(uv * vec2(6.0, 5.0));
			float r = fract(sin(dot(cell + floor(wp.xz / 37.0), vec2(12.9898, 78.233))) * 43758.5453);
			float win = smoothstep(0.32, 0.14, dot(tc, vec3(0.3333)));
			lit = win * step(r, 0.27) * (r < 0.135 ? 1.0 : 0.7);
		}
	} else {
		float sc = cust.g > 0.5 ? 4.5 : 12.0;
		tc = cust.g > 0.5 ? texture(roof_slate, wp.xz / sc).rgb : texture(roof_flat, wp.xz / sc).rgb;
		k = 0.1;
	}
	vec3 lc = to_linear(tint);
	vec3 vc = lc / max(0.12, dot(lc, vec3(0.3333)));
	vec3 col = tc * mix(vec3(1.0), vc * 0.85, k);
	if (far_fade > 0.0) {
		float d = length(wp - CAMERA_POSITION_WORLD);
		col = mix(col, lc * 0.9, smoothstep(900.0, 2600.0, d) * far_fade);
	}
	ALBEDO = col;
	EMISSION = vec3(1.0, 0.82, 0.5) * lit * night * 2.2;
	ROUGHNESS = 0.88;
	SPECULAR = 0.3;
}
