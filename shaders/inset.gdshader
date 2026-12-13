// The dark display window in the middle of the dashboard (HD .dc): radial glow from the centre,
// an inner shadow and a thin gold edge. centre / edge colours change with the banner state.
shader_type canvas_item;
uniform vec2 px = vec2(400.0, 70.0);
// px must be the window size in pixels; guarded so a missing size never hides the window
uniform vec3 centre : source_color = vec3(0.110, 0.075, 0.047);
uniform vec3 edge : source_color = vec3(0.047, 0.027, 0.020);

void fragment() {
	vec2 sz = max(px, vec2(8.0));
	vec2 p = UV * sz;
	vec2 q = (UV - 0.5) * 2.0;
	vec3 c = mix(centre, edge, clamp(length(q * vec2(0.75, 1.0)), 0.0, 1.0));
	float d = min(min(p.x, sz.x - p.x), min(p.y, sz.y - p.y));
	float top = p.y;
	c *= mix(0.35, 1.0, smoothstep(0.0, 7.0, d));
	c *= mix(0.55, 1.0, smoothstep(0.0, 5.0, top));
	if (d < 1.0) c = mix(c, vec3(0.788, 0.647, 0.290), 0.4);
	// rounded corners (3 px)
	vec2 cc = min(p, sz - p);
	float a = 1.0;
	if (cc.x < 3.0 && cc.y < 3.0) a = 1.0 - smoothstep(2.5, 3.5, length(vec2(3.0) - cc));
	COLOR = vec4(c, a);
}
