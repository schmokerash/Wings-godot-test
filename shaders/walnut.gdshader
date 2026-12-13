// The dashboard's walnut-and-brass panel (HD #dash): wood gradient with a warm highlight, two sets of
// fine grain lines, a 3 px brass frame graded top to bottom, and four brass rivets in the corners.
shader_type canvas_item;
uniform vec2 px = vec2(960.0, 80.0);

vec3 hex(int h) { return vec3(float((h >> 16) & 255), float((h >> 8) & 255), float(h & 255)) / 255.0; }

float stripe(vec2 p, float deg, float period, float width) {
	float a = radians(deg);
	float s = dot(p, vec2(sin(a), -cos(a)));
	return step(mod(s, period), width);
}

vec3 rivet(vec2 p, vec2 c, vec3 col) {
	float d = length(p - c);
	if (d < 1.4) return hex(0xfbe6a6);
	if (d < 2.4) return mix(hex(0xfbe6a6), hex(0x8a6020), (d - 1.4));
	if (d < 3.0) return mix(hex(0x8a6020), col, (d - 2.4) / 0.6);
	return col;
}

void fragment() {
	vec2 p = UV * px;
	float v = UV.y;
	vec3 c = v < 0.55 ? mix(hex(0x4e2e19), hex(0x311c0f), v / 0.55) : mix(hex(0x311c0f), hex(0x22130a), (v - 0.55) / 0.45);
	vec2 e = (UV - vec2(0.3, 0.0)) / vec2(0.7, 1.0);
	float r = length(e);
	c = mix(c, hex(0x6a4024), (1.0 - smoothstep(0.0, 0.6, r)));
	c = mix(c, vec3(0.0), stripe(p, 87.0, 13.0, 1.0) * 0.22);
	c = mix(c, vec3(1.0, 0.863, 0.667), stripe(p, 91.0, 9.0, 2.0) * 0.035);
	c += vec3(1.0, 0.85, 0.63) * 0.2 * step(p.y, 4.0) * step(3.0, p.y);
	// brass frame
	float edge = min(min(p.x, px.x - p.x), min(p.y, px.y - p.y));
	if (edge < 3.0) {
		vec3 b = v < 0.35 ? mix(hex(0xf6dc94), hex(0xb0802e), v / 0.35) : v < 0.55 ? mix(hex(0xb0802e), hex(0xf0d07a), (v - 0.35) / 0.2) : mix(hex(0xf0d07a), hex(0x7a5418), (v - 0.55) / 0.45);
		c = b;
	} else {
		c = rivet(p, vec2(8.0, 8.0), c);
		c = rivet(p, vec2(px.x - 8.0, 8.0), c);
		c = rivet(p, vec2(8.0, px.y - 8.0), c);
		c = rivet(p, vec2(px.x - 8.0, px.y - 8.0), c);
	}
	COLOR = vec4(c, 1.0);
}
