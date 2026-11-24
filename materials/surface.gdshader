shader_type spatial;

uniform vec4 base_color : source_color = vec4(0.48, 0.30, 0.16, 1.0);
uniform int pattern = 0; // wood, planks, fabric, stone
uniform float roughness = 0.8;
uniform float detail = 0.24;
varying vec3 local_point;
varying vec3 world_point;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
		mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	local_point = VERTEX;
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = vec2(local_point.x, local_point.z + local_point.y * 0.65);
	float value = 0.0;
	if (pattern == 1) {
		p = world_point.xz;
		float row = floor(p.y / 0.19);
		vec2 plank = vec2(p.x / 1.55 + hash(vec2(row, 4.0)), p.y / 0.19);
		vec2 edge = min(fract(plank), 1.0 - fract(plank));
		float joint = min(smoothstep(0.0006, 0.003, edge.x),
			smoothstep(0.003, 0.015, edge.y));
		value = (hash(floor(plank)) - 0.5) * 1.4 - (1.0 - joint) * 1.8;
	}
	if (pattern < 2) {
		float grain = noise(vec2(p.x * 3.0, p.y * 69.0));
		value += (grain - 0.5) * 0.8;
		value += sin(p.y * 164.0 + noise(p * 8.0) * 9.0) * 0.12;
	} else if (pattern == 2) {
		vec3 weave = sin(local_point * vec3(860.0, 830.0, 910.0));
		value = dot(weave, vec3(0.16)) + noise(p * 32.0) - 0.5;
	} else {
		value = noise(p * 11.0) * 0.65 + noise(p * 59.0) * 0.35 - 0.5;
	}
	ALBEDO = base_color.rgb * (1.0 + value * detail);
	ROUGHNESS = roughness;
}
