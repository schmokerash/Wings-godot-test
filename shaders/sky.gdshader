// The sky for every look: a gradient from the horizon haze to the zenith, a sun (or moon) disc with
// a soft glow, and at night a field of stars. Colours come from the look (scripts/looks.gd).
shader_type sky;
render_mode use_debanding;

uniform vec3 top_col : source_color = vec3(0.37, 0.56, 0.75);
uniform vec3 hor_col : source_color = vec3(0.94, 0.88, 0.77);
uniform vec3 ground_col : source_color = vec3(0.24, 0.43, 0.53);
uniform float curve = 0.35;
uniform float energy = 1.0;
uniform vec3 sun_col : source_color = vec3(1.0, 0.94, 0.86);
uniform float sun_size = 0.025;
uniform float glow = 0.35;
uniform float stars = 0.0;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 c;
	if (h >= 0.0) {
		c = mix(hor_col, top_col, pow(clamp(h, 0.0, 1.0), curve));
	} else {
		c = mix(hor_col, ground_col, pow(clamp(-h * 4.0, 0.0, 1.0), 0.6));
	}
	if (LIGHT0_ENABLED) {
		float s = dot(d, LIGHT0_DIRECTION);
		c += sun_col * glow * pow(max(s, 0.0), 10.0) * 0.6 + sun_col * glow * pow(max(s, 0.0), 120.0);
		float disc = smoothstep(cos(sun_size), cos(sun_size * 0.7), s);
		c = mix(c, sun_col * 2.5, disc * step(-0.02, h));
	}
	if (stars > 0.0 && h > 0.0 && !AT_CUBEMAP_PASS) {
		vec3 q = floor(d * 420.0);
		float r = hash(q);
		float tw = 0.7 + 0.3 * sin(TIME * 2.0 + r * 40.0);
		c += vec3(1.0, 0.965, 0.88) * step(0.9965, r) * stars * tw * smoothstep(0.0, 0.15, h);
	}
	COLOR = c * energy;
}
