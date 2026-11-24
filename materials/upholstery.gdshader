shader_type spatial;

uniform vec4 base_color : source_color = vec4(0.38, 0.23, 0.15, 1.0);
instance uniform vec3 half_size = vec3(0.28, 0.10, 0.28);
instance uniform float radius = 0.065;
varying vec3 cloth_position;

void vertex() {
	vec3 extent = min(half_size, vec3(radius));
	vec3 unit = VERTEX / half_size;
	// Concentrate a few mesh subdivisions near each rounded corner.
	vec3 inset = min(4.0 * extent, half_size) * 0.99;
	vec3 edge = smoothstep(vec3(0.65), vec3(1.0), abs(unit));
	vec3 spaced = sign(unit) * (min(abs(unit) / 0.65, vec3(1.0)) * (half_size - inset) + edge * inset);
	vec3 interior = clamp(spaced, -half_size + extent, half_size - extent);
	vec3 normal = normalize(spaced - interior);
	VERTEX = interior + normal * extent;
	NORMAL = normal;
	cloth_position = VERTEX;
}

void fragment() {
	vec3 weave = sin(cloth_position * vec3(730.0, 870.0, 910.0));
	ALBEDO = base_color.rgb * (1.0 + 0.035 * (weave.x + weave.y + weave.z));
	ROUGHNESS = 0.91;
}
