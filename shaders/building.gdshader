// City buildings: facade and roof textures from two texture arrays (slice order in data/facades.json),
// mapped from each box's own corner so windows line up with the ground and the building edges.
// Instance custom data: r = facade slice, g = roof slice, b = 1 for pitched roofs (all roof, never wall).
// Instance colour tints the texture lightly.
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform sampler2DArray facades : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray roofs : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 fac_info[24];   // x = tile metres, y = bays, z = floors per tile, w = window darkness threshold
uniform float roof_tile[8];
uniform float far_fade = 0.0; // 1 on the far carpet: textures blend into the plain block colour with distance
uniform float night = 0.0;    // 1 at night: a share of the windows are lit

varying vec3 wp;
varying vec3 wn;
varying vec2 fuv;      // facade coordinates in metres from the box's bottom corner
varying flat ivec2 slice;
varying flat int roof_only;
varying vec3 tint;

vec3 to_linear(vec3 c) { return pow(c, vec3(2.2)); }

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

void fragment() {
	vec3 n = normalize(wn);
	vec3 tc;
	float k;
	float lit = 0.0;
	if (roof_only == 0 && abs(n.y) < 0.45) {
		vec4 fi = fac_info[clamp(slice.x, 0, 23)];
		// texture v runs down the image: the image's bottom edge sits on the box's base
		vec2 uv = vec2(fuv.x, -fuv.y) / fi.x;
		tc = texture(facades, vec3(uv, float(slice.x))).rgb;
		k = 0.12;
		if (night > 0.0) {
			// windows are the dark parts of the facade; about one in seven is lit, at varied brightness.
			// Some buildings are dark altogether. Once a window is smaller than a pixel the pattern only
			// flickers, so with distance it fades into a soft even glow.
			vec2 gcell = uv * fi.yz;
			vec2 cell = floor(gcell);
			vec2 bld = floor(wp.xz / 37.0);
			float r = fract(sin(dot(cell + bld, vec2(12.9898, 78.233))) * 43758.5453);
			float awake = step(0.3, fract(sin(dot(bld, vec2(41.3, 17.7))) * 9731.37));
			float win = smoothstep(fi.w, fi.w * 0.44, dot(tc, vec3(0.3333)));
			float near_lit = win * step(r, 0.13) * (0.5 + 3.8 * r) * awake;
			vec2 fw = fwidth(gcell);
			float blur = smoothstep(0.7, 1.6, max(fw.x, fw.y));
			lit = mix(near_lit, 0.16 * awake, blur);
		}
	} else {
		int ri = clamp(slice.y, 0, 7);
		tc = texture(roofs, vec3(wp.xz / roof_tile[ri], float(ri))).rgb;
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
	EMISSION = vec3(1.0, 0.8, 0.48) * lit * night * 2.6;
	ROUGHNESS = 0.88;
	SPECULAR = 0.3;
}
