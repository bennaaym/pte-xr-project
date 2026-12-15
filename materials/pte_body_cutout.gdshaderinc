// Shared PTE body cutout code: proxy inflation, environment-depth body test and the
// Hard / Soft / Dithered edge coverage. Included by the core and rim cutout passes.

// Driven by HandMeshPassthrough. Declared in project.godot.
global uniform int PTE_CUTOUT_MODE;
global uniform float PTE_PROXY_INFLATION;
global uniform bool PTE_USE_ENVIRONMENT_DEPTH;
global uniform bool PTE_PREMULTIPLIED_OUTPUT;

// Published by the OpenXR Vendors XR_META_environment_depth extension.
global uniform bool META_ENVIRONMENT_DEPTH_AVAILABLE;
global uniform highp sampler2DArray META_ENVIRONMENT_DEPTH_TEXTURE : filter_nearest, repeat_disable, hint_default_black;
global uniform highp vec2 META_ENVIRONMENT_DEPTH_TEXEL_SIZE;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_LEFT;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_RIGHT;

uniform sampler2D room_color : hint_screen_texture, filter_nearest, repeat_disable;
// Soft and dithered proxy edges ramp coverage over this range of |N.V|.
uniform float mesh_edge_softness : hint_range(0.05, 1.0) = 0.45;
// Coarse body proxies need sensor trimming. Tracked hand meshes already provide
// the finger silhouette; low-resolution or delayed depth must not erase it.
uniform bool use_environment_depth = true;
// Sensor surfaces up to this far behind the proxy surface count as the body (meters).
uniform float body_depth_tolerance : hint_range(0.0, 0.3) = 0.06;
// Soft and dithered depth edges filter over this radius (environment depth texels).
uniform float depth_filter_radius : hint_range(0.5, 4.0) = 1.5;

const int MODE_HARD = 0;
const int MODE_SOFT = 1;
const int MODE_DITHERED = 2;

varying vec3 world_position;


void vertex() {
	VERTEX += normalize(NORMAL) * PTE_PROXY_INFLATION;
	world_position = VERTEX;
}


float interleaved_gradient_noise(vec2 pixel) {
	return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}


// 1.0 when the sensor sees a valid surface in front of the depth limit.
float sensor_is_body(vec2 uv, float layer, float limit) {
	highp float sensor = texture(META_ENVIRONMENT_DEPTH_TEXTURE, vec3(uv, layer)).r;
	return (sensor > 0.0 && sensor < limit) ? 1.0 : 0.0;
}


// Percentage-closer test, bilinearly weighted over the four nearest depth texels.
float sensor_is_body_bilinear(vec2 uv, float layer, float limit) {
	vec2 texel = META_ENVIRONMENT_DEPTH_TEXEL_SIZE;
	vec2 p = uv / texel - 0.5;
	vec2 f = fract(p);
	vec2 uv00 = (floor(p) + 0.5) * texel;
	float b00 = sensor_is_body(uv00, layer, limit);
	float b10 = sensor_is_body(uv00 + vec2(texel.x, 0.0), layer, limit);
	float b01 = sensor_is_body(uv00 + vec2(0.0, texel.y), layer, limit);
	float b11 = sensor_is_body(uv00 + texel, layer, limit);
	return mix(mix(b00, b10, f.x), mix(b01, b11, f.x), f.y);
}


// Fraction of this proxy pixel where the depth sensor sees the real body.
float depth_coverage(int mode, vec3 camera_position, bool left_eye, float layer) {
	highp mat4 projection_view = left_eye
			? META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_LEFT : META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_RIGHT;
	highp vec4 surface = projection_view * vec4(world_position, 1.0);
	if (surface.w <= 0.0) {
		return 1.0;
	}
	vec2 uv = surface.xy / surface.w * 0.5 + 0.5;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		// Outside the depth sensor frustum the tracked proxy is the best estimate.
		return 1.0;
	}
	// Real surfaces farther than the proxy plus a tolerance are the room behind the body.
	vec3 ray = normalize(world_position - camera_position);
	highp vec4 far_limit = projection_view * vec4(world_position + ray * body_depth_tolerance, 1.0);
	float limit = far_limit.z / far_limit.w * 0.5 + 0.5;
	if (mode == MODE_HARD) {
		return sensor_is_body(uv, layer, limit);
	}
	vec2 r = META_ENVIRONMENT_DEPTH_TEXEL_SIZE * depth_filter_radius;
	float body = 2.0 * sensor_is_body_bilinear(uv, layer, limit);
	body += sensor_is_body_bilinear(uv + vec2(r.x, r.y), layer, limit);
	body += sensor_is_body_bilinear(uv + vec2(-r.x, r.y), layer, limit);
	body += sensor_is_body_bilinear(uv + vec2(r.x, -r.y), layer, limit);
	body += sensor_is_body_bilinear(uv + vec2(-r.x, -r.y), layer, limit);
	return body / 6.0;
}


// Fraction of this pixel that shows the real body, after the active edge treatment.
// Arguments are fragment built-ins, which helper functions cannot read directly.
float cutout_coverage(vec3 normal, vec3 view, vec3 camera_position, bool left_eye, float layer, vec2 pixel) {
	int mode = clamp(PTE_CUTOUT_MODE, MODE_HARD, MODE_DITHERED);
	float coverage = 1.0;
	if (mode != MODE_HARD) {
		// |N.V| falls to zero at the proxy silhouette, giving a feathered rim.
		coverage = smoothstep(0.0, mesh_edge_softness, abs(dot(normalize(normal), normalize(view))));
	}
	if (use_environment_depth && PTE_USE_ENVIRONMENT_DEPTH && META_ENVIRONMENT_DEPTH_AVAILABLE) {
		coverage *= depth_coverage(mode, camera_position, left_eye, layer);
	}
	if (mode == MODE_DITHERED) {
		// A stable high-frequency threshold turns partial coverage into a binary stipple.
		coverage = coverage > interleaved_gradient_noise(pixel) ? 1.0 : 0.0;
	}
	return clamp(coverage, 0.0, 1.0);
}
