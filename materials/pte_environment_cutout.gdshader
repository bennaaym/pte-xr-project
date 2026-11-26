shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_test_disabled, depth_draw_never, blend_sub;

// Compile the exact same sampling and selection functions as every debug view.
#include "res://materials/pte_depth_selection.gdshaderinc"

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float selected = get_virtual_selection(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, EYE_OFFSET, uint(VIEW_INDEX));
	if (selected == 0.0) {
		discard;
	}
	vec4 room = textureLod(virtual_color, SCREEN_UV, 0.0);

	// blend_sub subtracts the captured virtual color and alpha at selected
	// pixels, leaving transparent black for the OpenXR passthrough layer.
	ALBEDO = room.rgb;
	ALPHA = 1.0;
}
