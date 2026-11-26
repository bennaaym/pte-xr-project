global uniform bool META_ENVIRONMENT_DEPTH_AVAILABLE;
global uniform highp sampler2DArray META_ENVIRONMENT_DEPTH_TEXTURE : filter_nearest, repeat_disable, hint_default_black;
global uniform highp vec2 META_ENVIRONMENT_DEPTH_TEXEL_SIZE;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_LEFT;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_RIGHT;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_INV_PROJECTION_VIEW_LEFT;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_INV_PROJECTION_VIEW_RIGHT;

uniform highp mat4 play_from_world;
uniform sampler2D virtual_color : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D virtual_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float maximum_cutout_distance : hint_range(0.25, 10.0, 0.05) = 0.75;
uniform float depth_bias_m : hint_range(-0.2, 0.2, 0.001) = 0.02;
uniform int environment_filter : hint_range(0, 2) = 1;

mat4 depth_from_play(uint view_index) {
	return view_index == uint(0) ? META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_LEFT : META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_RIGHT;
}

mat4 play_from_depth(uint view_index) {
	return view_index == uint(0) ? META_ENVIRONMENT_DEPTH_INV_PROJECTION_VIEW_LEFT : META_ENVIRONMENT_DEPTH_INV_PROJECTION_VIEW_RIGHT;
}

float sample_nearest_depth(vec2 uv, uint view_index) {
	return texture(META_ENVIRONMENT_DEPTH_TEXTURE, vec3(uv, float(view_index))).r;
}

float get_sensor_preview(vec2 uv, uint view_index) {
	if (!META_ENVIRONMENT_DEPTH_AVAILABLE) {
		return 0.0;
	}
	highp float raw_depth = sample_nearest_depth(uv, view_index);
	return raw_depth > 0.0 && raw_depth < 1.0 ? sqrt(1.0 - raw_depth) : 0.0;
}

float sample_bilinear_depth(vec2 uv, uint view_index) {
	vec2 pixel = uv / META_ENVIRONMENT_DEPTH_TEXEL_SIZE - vec2(0.5);
	vec2 base = floor(pixel);
	vec2 fraction = fract(pixel);
	vec2 uv00 = (base + vec2(0.5)) * META_ENVIRONMENT_DEPTH_TEXEL_SIZE;
	float d00 = sample_nearest_depth(uv00, view_index);
	float d10 = sample_nearest_depth(uv00 + vec2(META_ENVIRONMENT_DEPTH_TEXEL_SIZE.x, 0.0), view_index);
	float d01 = sample_nearest_depth(uv00 + vec2(0.0, META_ENVIRONMENT_DEPTH_TEXEL_SIZE.y), view_index);
	float d11 = sample_nearest_depth(uv00 + META_ENVIRONMENT_DEPTH_TEXEL_SIZE, view_index);
	if (min(min(d00, d10), min(d01, d11)) <= 0.000001) {
		return 0.0;
	}
	return mix(mix(d00, d10, fraction.x), mix(d01, d11, fraction.x), fraction.y);
}

float read_environment_distance(vec2 uv, uint view_index, mat4 depth_to_play, vec3 eye_play) {
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return 0.0;
	}
	highp float raw_depth = environment_filter == 0 ? sample_nearest_depth(uv, view_index) : sample_bilinear_depth(uv, view_index);
	if (!(raw_depth > 0.0 && raw_depth < 1.0)) {
		return 0.0;
	}
	highp vec4 play_position = depth_to_play * vec4(uv * 2.0 - 1.0, raw_depth * 2.0 - 1.0, 1.0);
	if (!(play_position.w > 0.000001)) {
		return 0.0;
	}
	return distance(play_position.xyz / play_position.w, eye_play);
}

float compare_depth(float real_distance_m, float virtual_distance_m) {
	return float(real_distance_m > 0.0 && real_distance_m <= maximum_cutout_distance && real_distance_m + depth_bias_m < virtual_distance_m);
}

// This is the one selection implementation used by mask, overlay, and PTE.
float select_virtual_pixel(vec2 depth_uv, float virtual_distance_m, uint view_index, mat4 depth_to_play, vec3 eye_play) {
	if (environment_filter < 2) {
		return compare_depth(read_environment_distance(depth_uv, view_index, depth_to_play, eye_play), virtual_distance_m);
	}
	float selected = 0.0;
	float valid_count = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 tap_uv = depth_uv + vec2(float(x), float(y)) * META_ENVIRONMENT_DEPTH_TEXEL_SIZE;
			float real_distance_m = read_environment_distance(tap_uv, view_index, depth_to_play, eye_play);
			valid_count += float(real_distance_m > 0.0);
			selected += compare_depth(real_distance_m, virtual_distance_m);
		}
	}
	return float(valid_count >= 5.0 && selected * 2.0 >= valid_count);
}

bool project_into_depth(vec3 play_position, uint view_index, out vec2 depth_uv) {
	depth_uv = vec2(-1.0);
	highp vec4 depth_clip = depth_from_play(view_index) * vec4(play_position, 1.0);
	if (!(depth_clip.w > 0.000001)) {
		return false;
	}
	depth_uv = depth_clip.xy / depth_clip.w * 0.5 + 0.5;
	return all(greaterThanEqual(depth_uv, vec2(0.0))) && all(lessThanEqual(depth_uv, vec2(1.0)));
}

float get_virtual_selection(vec2 screen_uv, mat4 inverse_projection, mat4 inverse_view, vec3 eye_offset, uint view_index) {
	if (!META_ENVIRONMENT_DEPTH_AVAILABLE) {
		return 0.0;
	}
	highp float scene_depth = textureLod(virtual_depth, screen_uv, 0.0).r;
	if (scene_depth <= 0.0) {
		return 0.0;
	}
	highp mat4 play_from_view = play_from_world * inverse_view;
	highp vec4 view_position = inverse_projection * vec4(screen_uv * 2.0 - 1.0, scene_depth, 1.0);
	highp vec3 virtual_play = (play_from_view * (view_position / view_position.w)).xyz;
	highp vec3 eye_play = (play_from_view * vec4(eye_offset, 1.0)).xyz;
	vec2 depth_uv;
	if (!project_into_depth(virtual_play, view_index, depth_uv)) {
		return 0.0;
	}
	return select_virtual_pixel(depth_uv, distance(virtual_play, eye_play), view_index, play_from_depth(view_index), eye_play);
}

float get_screen_environment_distance(vec2 screen_uv, mat4 inverse_projection, mat4 inverse_view, vec3 eye_offset, uint view_index) {
	if (!META_ENVIRONMENT_DEPTH_AVAILABLE) {
		return 0.0;
	}
	highp mat4 play_from_view = play_from_world * inverse_view;
	highp vec3 eye_play = (play_from_view * vec4(eye_offset, 1.0)).xyz;
	// The preview projects a far point on the eye ray without using room depth.
	highp vec4 view_position = inverse_projection * vec4(screen_uv * 2.0 - 1.0, 0.0, 1.0);
	highp vec3 far_play = (play_from_view * (view_position / view_position.w)).xyz;
	vec2 depth_uv;
	if (!project_into_depth(far_play, view_index, depth_uv)) {
		return 0.0;
	}
	return read_environment_distance(depth_uv, view_index, play_from_depth(view_index), eye_play);
}
