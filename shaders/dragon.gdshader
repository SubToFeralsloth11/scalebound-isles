shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

uniform vec3 pal[11] : source_color;
uniform float glow_power = 1.0;
uniform float pulse_phase = 0.0;
uniform float dirt = 0.0;
uniform float wet = 0.0;
uniform float flash = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform vec3 rim_color : source_color = vec3(0.75, 0.88, 1.0);
uniform float dissolve = 0.0;

varying flat int zone;
varying vec3 mpos;
varying float viewy;

void vertex() {
	zone = int(COLOR.r * 16.0);
	mpos = VERTEX;
	viewy = (MODEL_MATRIX * vec4(NORMAL, 0.0)).y;
}

float hash(vec3 p) {
	return fract(sin(dot(floor(p), vec3(12.99, 78.23, 37.72))) * 43758.5);
}

void fragment() {
	vec3 base = pal[clamp(zone, 0, 10)];
	vec3 col = mix(base, pal[2], UV.x);
	// Shade shifts hue a little instead of only going grey.
	float s = COLOR.g;
	col = mix(col * vec3(0.50, 0.42, 0.62), col, smoothstep(0.0, 0.5, s));
	col = mix(col, min(col * 1.25 + 0.06, vec3(1.0)), smoothstep(0.5, 1.0, s));
	bool eye = zone >= 6 && zone <= 8;
	if (!eye && dirt > 0.01) {
		vec3 q = mpos * 7.0;
		float n = hash(q) * 0.6 + hash(q * 2.3 + 4.0) * 0.4;
		col = mix(col, vec3(0.16, 0.085, 0.04), step(1.0 - dirt * 0.62, n) * 0.85);
	}
	col = mix(col, tint.rgb, tint.a);
	if (dissolve > 0.0) {
		float d = hash(mpos * 14.0);
		if (d < dissolve) discard;
	}
	ALBEDO = mix(col, vec3(1.0), flash);
	ROUGHNESS = 1.0;
	AO = COLOR.a;
	float pulse = 0.80 + 0.20 * sin(TIME * 2.2 + pulse_phase + mpos.z * 2.5);
	float g = COLOR.b * glow_power * (zone == 6 || zone == 8 ? 1.0 : pulse);
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	float rim = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 3.0) * (0.35 + 0.65 * clamp(viewy * 0.5 + 0.5, 0.0, 1.0));
	vec3 gcol = zone == 5 ? mix(col, pal[5], 0.4) : (zone == 6 || zone == 8 ? col : pal[5]);
	EMISSION = gcol * g * 0.95 + rim_color * rim * (eye ? 0.0 : 0.22 + wet * 0.5) * (1.0 - tint.a * 0.5);
	// Thin wings let the sun through.
	if (UV.y > 0.5) {
		BACKLIGHT = col * 0.55;
	}
}
