// (pc77, web patch 77's ugFloorMat) the garage's dark showroom floor, lit by the car's underglow: floor colour x the LED strips' light
// (underglow.gdshaderinc) added to its lighting, so the floor keeps its own look
shader_type spatial;

#include "res://shaders/underglow.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 albedo_col : source_color = vec4(0.17, 0.17, 0.18, 1.0);
uniform float ug_on = 0.0;
uniform mat4 ug_inv;               // the world to the kart's own units, from the body's centre
uniform vec3 ug_col = vec3(0.0);   // linear: colour x brightness / the floor's own colour at the middle
// the car's own shadow on the floor, built in: the world to the car's footprint (its middle, turning with it), and the footprint's
// half length, half width, soft edge and depth. As ambient occlusion it also takes the room's reflection out from under the car,
// which the sun's shadow alone cannot (that is what kept the car looking afloat on this polished floor)
uniform mat4 sh_inv;
uniform vec4 sh_box = vec4(0.0);

void fragment() {
	vec3 alb = texture(albedo_tex, UV).rgb * albedo_col.rgb;
	ALBEDO = alb;
	ROUGHNESS = 0.62;
	METALLIC = 0.0;
	SPECULAR = 0.25;
	if (sh_box.x > 0.0) {
		vec3 wq = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 q = (sh_inv * vec4(wq, 1.0)).xz;
		float r = min(sh_box.x, sh_box.y) * 0.45;
		vec2 e = abs(q) - (sh_box.xy - r);
		float d = length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - r;   // < 0 inside the footprint
		float occ = 1.0 - sh_box.w * (1.0 - smoothstep(-r * 0.9, sh_box.z, d));
		AO = occ;
		AO_LIGHT_AFFECT = 0.7;
	}
	if (ug_on > 0.5) {
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 p = (ug_inv * vec4(wp, 1.0)).xz;
		EMISSION = alb * ug_col * ug_ls(p);
	}
}
