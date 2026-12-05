// The phone's ambient occlusion. Its renderer has no SSAO, the PC's single biggest step in realism (the soft dark where
// things meet: a kart on the road, a wall on the ground, the inside of a wheel arch), so this is that effect done by
// hand: one pass over the screen, after everything solid is drawn, reading the depth buffer. Each pixel looks at a
// dozen points round it within RADIUS world units, counts how much of what it faces is in the way, and darkens the
// picture under it by that much (a multiply, so the sky and anything far stays as it is).
shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float radius = 2.5;       // world units (the PC's env.ssao_radius)
uniform float intensity = 1.0;
uniform float power = 1.5;
uniform float max_dist = 500.0;   // further than this, nothing (the PC's own fades out too)
uniform float min_ao = 0.35;

const int N = 12;
// The Mobile renderer keeps its colours at half strength (room for brighter-than-white in a small buffer) and doubles
// them at the end, so a multiply of 1.0 written plainly would halve the whole picture: write twice the factor there.
#if CURRENT_RENDERER == RENDERER_MOBILE
const float LUM = 2.0;
#else
const float LUM = 1.0;
#endif

void vertex() {
	// the quad covers the whole screen whatever the camera
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

vec3 vpos(vec2 uv, mat4 ip) {
	float d = texture(depth_tex, uv).r;
	vec4 p = ip * vec4(uv * 2.0 - 1.0, d, 1.0);
	return p.xyz / p.w;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 P = vpos(uv, INV_PROJECTION_MATRIX);
	float z = -P.z;
	if (z <= 0.0 || z > max_dist) {
		ALBEDO = vec3(1.0) * LUM;
	} else {
		// the surface's facing, from the neighbours on whichever side is the same surface (no seams at an edge)
		vec2 px = 1.0 / VIEWPORT_SIZE;
		vec3 pr = vpos(uv + vec2(px.x, 0.0), INV_PROJECTION_MATRIX) - P;
		vec3 pl = P - vpos(uv - vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
		vec3 pu = vpos(uv + vec2(0.0, px.y), INV_PROJECTION_MATRIX) - P;
		vec3 pd = P - vpos(uv - vec2(0.0, px.y), INV_PROJECTION_MATRIX);
		vec3 dx = abs(pr.z) < abs(pl.z) ? pr : pl;
		vec3 dy = abs(pu.z) < abs(pd.z) ? pu : pd;
		vec3 n = normalize(cross(dx, dy));
		if (dot(n, -P) < 0.0) {
			n = -n;
		}
		// the radius on screen (a fraction of its height), capped so a close-up does not sample the whole screen
		float r = clamp(radius * PROJECTION_MATRIX[1][1] * 0.5 / z, 3.0 * px.y, 0.12);
		vec2 asp = vec2(VIEWPORT_SIZE.y / VIEWPORT_SIZE.x, 1.0);
		// a different turn of the sample spiral on each pixel of a 4x4 block: the grain is fine and even
		vec2 fc = mod(FRAGCOORD.xy, 4.0);
		float rot = (fc.x * 4.0 + fc.y) * 0.3927 + fract(sin(dot(floor(FRAGCOORD.xy / 4.0), vec2(12.9898, 78.233))) * 43758.5453) * 0.4;
		float occ = 0.0;
		for (int i = 0; i < N; i++) {
			float t = (float(i) + 0.5) / float(N);
			float a = rot + float(i) * 2.39996;
			vec2 o = vec2(cos(a), sin(a)) * r * sqrt(t) * asp;
			vec3 v = vpos(uv + o, INV_PROJECTION_MATRIX) - P;
			float l = length(v);
			float f = 1.0 - smoothstep(radius * 0.5, radius * 1.5, l);   // nothing far in front counts (a kart in front of a hill)
			occ += max(0.0, dot(v, n) / max(l, 1e-4) - 0.12) * f;
		}
		float ao = 1.0 - intensity * occ / float(N);
		ao = pow(clamp(ao, 0.0, 1.0), power);
		ao = mix(1.0, ao, 1.0 - smoothstep(max_dist * 0.6, max_dist, z));
		ALBEDO = vec3(max(ao, min_ao)) * LUM;
	}
}
