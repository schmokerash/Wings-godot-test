// The dashboard: the mahogany plank texture, a brass frame on three sides, brass screws in the
// corners, and a padded leather bolster with stitching along the bottom.
shader_type canvas_item;
uniform vec2 px = vec2(960.0, 94.0);
uniform float leather_h = 14.0;
uniform sampler2D wood : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D screw : source_color, filter_linear_mipmap;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec4 over(vec4 base, vec4 top) { return vec4(mix(base.rgb, top.rgb, top.a), 1.0); }

vec4 screw_at(vec2 p, vec2 c, vec4 col) {
	vec2 q = (p - c) / 11.0 + 0.5;
	if (q.x < 0.0 || q.y < 0.0 || q.x > 1.0 || q.y > 1.0) return col;
	return over(col, texture(screw, q));
}

vec3 leather(vec2 p, float t) {
	float roll = sin(t * 3.14159);
	vec3 c = mix(vec3(0.16, 0.08, 0.04), vec3(0.42, 0.24, 0.14), pow(roll, 0.8));
	c *= 0.9 + 0.12 * hash(floor(p * 0.7));
	// stitching near both edges
	if ((abs(t - 0.2) < 0.045 || abs(t - 0.82) < 0.045) && mod(p.x, 8.0) < 4.2) c = mix(c, vec3(0.78, 0.68, 0.52), 0.7);
	return c;
}

void fragment() {
	vec2 p = UV * px;
	float wb = px.y - leather_h;
	vec3 c;
	if (p.y < wb) {
		vec2 uv = vec2(p.x / (wb * 8.0), p.y / wb * 0.92 + 0.04);
		c = texture(wood, uv).rgb;
		c *= mix(1.08, 0.72, smoothstep(0.35, 1.0, p.y / wb));
		float edge = min(min(p.x, px.x - p.x), p.y);
		if (edge < 3.0) {
			c = mix(vec3(0.953, 0.863, 0.596), vec3(0.6, 0.45, 0.16), clamp(edge / 3.0 + p.y / wb * 0.5, 0.0, 1.0));
		}
		vec4 s = vec4(c, 1.0);
		s = screw_at(p, vec2(10.0, 10.0), s);
		s = screw_at(p, vec2(px.x - 10.0, 10.0), s);
		s = screw_at(p, vec2(10.0, wb - 9.0), s);
		s = screw_at(p, vec2(px.x - 10.0, wb - 9.0), s);
		c = s.rgb * mix(1.0, 0.65, smoothstep(wb - 3.0, wb, p.y));
	} else {
		c = leather(p, (p.y - wb) / leather_h);
	}
	COLOR = vec4(c, 1.0);
}
