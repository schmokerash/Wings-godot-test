// The HD film look over the 3D view (applyFilm): colour, tinted (sepia .42, saturate .92, contrast 1.05)
// or silent (greyscale, sepia .55, contrast 1.15, brightness .95), with moving film grain.
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform int mode = 1;
uniform float grain = 0.07;

vec3 sepia(vec3 c, float a) {
	vec3 s = vec3(dot(c, vec3(0.393, 0.769, 0.189)), dot(c, vec3(0.349, 0.686, 0.168)), dot(c, vec3(0.272, 0.534, 0.131)));
	return mix(c, s, a);
}

vec3 saturate_css(vec3 c, float s) {
	mat3 m = mat3(
		vec3(0.213 + 0.787 * s, 0.213 - 0.213 * s, 0.213 - 0.213 * s),
		vec3(0.715 - 0.715 * s, 0.715 + 0.285 * s, 0.715 - 0.715 * s),
		vec3(0.072 - 0.072 * s, 0.072 - 0.072 * s, 0.072 + 0.928 * s));
	return m * c;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	if (mode == 1) {
		c = sepia(c, 0.42);
		c = saturate_css(c, 0.92);
		c = (c - 0.5) * 1.05 + 0.5;
	} else if (mode == 2) {
		c = vec3(dot(c, vec3(0.2126, 0.7152, 0.0722)));
		c = sepia(c, 0.55);
		c = (c - 0.5) * 1.15 + 0.5;
		c *= 0.95;
	}
	if (grain > 0.0) {
		vec2 g = floor(SCREEN_UV * vec2(480.0, 270.0));
		float n = hash(g + floor(TIME * 24.0) * vec2(17.0, 31.0));
		c = mix(c, vec3(n), grain);
	}
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
