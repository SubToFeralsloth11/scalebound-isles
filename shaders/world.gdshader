shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
// Props and terrain: vertex colour carries everything. UV = (glow, sway).
uniform float glow_power = 1.0;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform float sway_amount = 0.06;
uniform vec3 dye : source_color = vec3(1.0);
varying vec3 vc;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float a = TIME * 1.7 + w.x * 0.45 + w.z * 0.35;
	VERTEX.x += sin(a) * UV.y * sway_amount;
	VERTEX.z += cos(a * 0.8) * UV.y * sway_amount * 0.6;
	vc = COLOR.rgb;
}

void fragment() {
	vec3 c = mix(vc * dye, tint.rgb, tint.a);
	ALBEDO = c;
	ROUGHNESS = 1.0;
	AO = COLOR.a;
	EMISSION = c * UV.x * glow_power * (0.85 + 0.15 * sin(TIME * 2.0));
}
