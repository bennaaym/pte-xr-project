shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix;

#include "res://materials/pte_depth_selection.gdshaderinc"

uniform int visualization_mode : hint_range(1, 3) = 1;
uniform bool show_sensor_depth = false;
const float DEPTH_PREVIEW_RANGE_M = 3.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	if (visualization_mode == 1) {
		float gray = 0.0;
		if (show_sensor_depth) {
			// Meta's texture uses OpenGL-style depth UVs.
			gray = get_sensor_preview(vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y), uint(VIEW_INDEX));
		} else {
			float real_distance_m = get_screen_environment_distance(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, EYE_OFFSET, uint(VIEW_INDEX));
			gray = clamp(real_distance_m / DEPTH_PREVIEW_RANGE_M, 0.0, 1.0);
		}
		ALBEDO = vec3(gray);
	} else {
		float selected = get_virtual_selection(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, EYE_OFFSET, uint(VIEW_INDEX));
		if (visualization_mode == 2) {
			ALBEDO = vec3(selected);
		} else {
			ALBEDO = vec3(0.0, 1.0, 0.08);
			if (selected == 0.0) {
				discard;
			}
		}
	}
	ALPHA = 1.0;
}
