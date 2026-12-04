shader_type canvas_item;
// a picture cut to a rounded rectangle (the garage's car view: web .g-view border-radius with overflow hidden)
uniform vec2 size_px = vec2(100.0);
uniform float radius_px = 17.0;

void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	vec2 p = UV * size_px;
	vec2 q = abs(p - size_px * 0.5) - (size_px * 0.5 - vec2(radius_px));
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius_px;
	c.a *= clamp(0.5 - d, 0.0, 1.0);
	COLOR = c;
}
