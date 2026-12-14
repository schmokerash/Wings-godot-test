// Shared by building.gdshader (instanced boxes) and building_mesh.gdshader (real OSM outlines):
// the facade and roof texturing, night windows and far-carpet fade. The including shader's vertex()
// fills wp, wn, fuv, slice, roof_only and tint.
uniform sampler2DArray facades : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray roofs : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 fac_info[32];   // x = tile metres, y = bays, z = floors per tile, w = window darkness threshold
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

void fragment() {
	vec3 n = normalize(wn);
	vec3 tc;
	float k;
	float lit = 0.0;
	if (roof_only == 0 && abs(n.y) < 0.45) {
		vec4 fi = fac_info[clamp(slice.x, 0, 31)];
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
