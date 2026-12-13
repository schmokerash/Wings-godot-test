// A wooden mount for the instruments (the pods behind the gauges, the centre console):
// mahogany with rounded top corners, a dark bevel, a screw in each corner and an optional leather base.
shader_type canvas_item;
uniform vec2 px = vec2(180.0, 180.0);
uniform float radius = 26.0;
uniform float leather_h = 0.0;
uniform sampler2D wood : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D screw : source_color, filter_linear_mipmap;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void fragment() {
	vec2 p = UV * px;
	// rounded top corners only
	float a = 1.0;
	vec2 cl = vec2(radius, radius);
	vec2 cr = vec2(px.x - radius, radius);
	float d = 0.0;
	if (p.y < radius && p.x < radius) d = length(p - cl) - radius;
	else if (p.y < radius && p.x > px.x - radius) d = length(p - cr) - radius;
	else d = -min(min(p.x, px.x - p.x), p.y);
	a = 1.0 - smoothstep(-0.5, 0.5, d);
	vec3 c;
	float wb = px.y - leather_h;
	if (p.y < wb) {
		c = texture(wood, vec2(p.x / 640.0, p.y / 160.0)).rgb;
		c *= mix(1.05, 0.75, smoothstep(0.3, 1.0, p.y / max(wb, 1.0)));
		// bevel: light on the top edge, dark round the rim
		float inside = -d;
		c = mix(c * 0.45, c, smoothstep(0.0, 4.0, inside));
		c += vec3(1.0, 0.85, 0.6) * 0.12 * (1.0 - smoothstep(0.0, 3.0, inside)) * step(p.y, px.y * 0.5);
		for (int i = 0; i < 4; i++) {
			vec2 sc = vec2(i % 2 == 0 ? 13.0 : px.x - 13.0, i < 2 ? radius * 0.55 + 6.0 : wb - 12.0);
			vec2 q = (p - sc) / 11.0 + 0.5;
			if (q.x >= 0.0 && q.y >= 0.0 && q.x <= 1.0 && q.y <= 1.0) {
				vec4 s = texture(screw, q);
				c = mix(c, s.rgb, s.a);
			}
		}
	} else {
		float t = (p.y - wb) / leather_h;
		c = mix(vec3(0.16, 0.08, 0.04), vec3(0.42, 0.24, 0.14), pow(sin(t * 3.14159), 0.8));
		c *= 0.9 + 0.12 * hash(floor(p * 0.7));
		if (abs(t - 0.25) < 0.05 && mod(p.x, 8.0) < 4.2) c = mix(c, vec3(0.78, 0.68, 0.52), 0.7);
	}
	COLOR = vec4(c, a);
}
