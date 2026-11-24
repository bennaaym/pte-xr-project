shader_type spatial;
render_mode unshaded, cull_disabled;

void fragment() {
	vec2 p = vec2(UV.x, 1.0 - UV.y);
	float envelope = -1.0;
	for (int i = 0; i < 5; i++) {
		float index = float(i);
		float x = 0.20 + index * 0.15 + sin(TIME * (2.3 + index * 0.39) + index * 3.0) * 0.035;
		float height = (0.42 + 0.43 * sin(index / 4.0 * 3.14159)) * (0.85 + 0.15 * sin(TIME * 5.1 + index * 4.0));
		float y = p.y / height;
		float width = (1.0 - y) * 0.115;
		float sway = sin(TIME * 3.5 + y * 5.0 + index) * y * 0.055;
		envelope = max(envelope, width - abs(p.x - x - sway));
	}
	if (envelope < 0.0) {
		discard;
	}
	vec3 orange = vec3(1.0, 0.14, 0.012);
	vec3 gold = vec3(1.0, 0.69, 0.13);
	vec3 yellow = vec3(1.0, 0.93, 0.67);
	ALBEDO = mix(mix(orange, gold, smoothstep(0.0, 0.036, envelope)),
		yellow, (1.0 - smoothstep(0.0, 0.48, p.y)) * 0.7);
}
