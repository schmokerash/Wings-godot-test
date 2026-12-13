// The dashboard panel, after a 1920s cockpit: warm figured mahogany, a brass frame on three sides,
// slotted brass screws in the corners, and a stitched leather roll along the bottom edge.
shader_type canvas_item;
uniform vec2 px = vec2(960.0, 80.0);

vec3 hex(int h) { return vec3(float((h >> 16) & 255), float((h >> 8) & 255), float(h & 255)) / 255.0; }

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

vec3 screw(vec2 p, vec2 c, vec3 col) {
	vec2 q = p - c;
	float d = length(q);
	if (d > 4.2) return d < 5.0 ? col * 0.75 : col;
	vec3 b = mix(hex(0xf3dc98), hex(0x7a5a1e), clamp((q.x + q.y) / 8.0 + 0.5, 0.0, 1.0));
	if (d > 3.4) b = hex(0x7a5a1e);
	// the slot
	vec2 s = vec2(0.8, 0.6);
	if (abs(dot(q, vec2(-s.y, s.x))) < 0.55 && d < 3.4) b = hex(0x3a2a10);
	return b;
}

void fragment() {
	vec2 p = UV * px;
	float leather_h = 9.0;
	float wood_bottom = px.y - leather_h;
	vec3 c;
	if (p.y < wood_bottom) {
		// figured mahogany: long wavy grain along the panel, darker streaks, a little sheen up top
		float v = p.y / wood_bottom;
		float warp = noise(vec2(p.x * 0.006, p.y * 0.05)) * 14.0 + sin(p.x * 0.011) * 4.0;
		float g = sin((p.y + warp) * 0.55) * 0.5 + 0.5;
		float fine = noise(vec2(p.x * 0.08, (p.y + warp) * 0.9));
		vec3 light = hex(0x9a5a30);
		vec3 dark = hex(0x5a2c14);
		c = mix(dark, light, 0.35 + 0.35 * g + 0.2 * fine);
		c *= 0.85 + 0.25 * noise(vec2(p.x * 0.002, 3.0));
		c = mix(c, c * 0.62, smoothstep(0.55, 1.0, v));
		c += hex(0xffd6a0) * 0.10 * (1.0 - smoothstep(0.0, 0.45, v));
		// brass frame on top and sides
		float edge = min(min(p.x, px.x - p.x), p.y);
		if (edge < 3.0) {
			c = mix(hex(0xf3dc98), hex(0x9a7428), clamp(edge / 3.0 + v * 0.4, 0.0, 1.0));
		} else {
			c = screw(p, vec2(9.0, 9.0), c);
			c = screw(p, vec2(px.x - 9.0, 9.0), c);
			c = screw(p, vec2(9.0, wood_bottom - 7.0), c);
			c = screw(p, vec2(px.x - 9.0, wood_bottom - 7.0), c);
		}
		// the panel's lower edge casts onto the leather
		c *= mix(1.0, 0.7, smoothstep(wood_bottom - 3.0, wood_bottom, p.y));
	} else {
		// rolled leather: shaded like a cylinder, with a line of stitching
		float t = (p.y - wood_bottom) / leather_h;
		float roll = sin(t * 3.14159);
		c = mix(hex(0x2a160c), hex(0x6a3a22), roll * 0.9);
		c *= 0.9 + 0.1 * noise(p * 0.35);
		if (abs(t - 0.38) < 0.07 && mod(p.x, 7.0) < 3.6) c = mix(c, hex(0xc8b08a), 0.75);
	}
	COLOR = vec4(c, 1.0);
}
