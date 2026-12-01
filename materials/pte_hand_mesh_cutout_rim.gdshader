shader_type spatial;
// Rim pass: blends the partial-coverage edge of Soft cutouts. Runs after every core pass
// (higher render_priority) and only where no proxy core already opened the pixel.
render_mode unshaded, fog_disabled, shadows_disabled, cull_back, depth_draw_never, blend_sub, world_vertex_coords;
stencil_mode read, compare_not_equal, 1;

#include "res://materials/pte_body_cutout.gdshaderinc"


void fragment() {
	float coverage = cutout_coverage(NORMAL, VIEW, CAMERA_POSITION_WORLD, VIEW_INDEX == VIEW_MONO_LEFT, float(VIEW_INDEX), FRAGCOORD.xy);
	if (coverage <= 0.0 || coverage >= 1.0) {
		discard;
	}
	// blend_sub writes rgb = room - ALBEDO * ALPHA and alpha = 1 - ALPHA * ALPHA.
	// With ALPHA = sqrt(coverage) the layer keeps 1 - coverage of the room.
	float strength = sqrt(coverage);
	ALPHA = strength;
	ALBEDO = PTE_PREMULTIPLIED_OUTPUT ? textureLod(room_color, SCREEN_UV, 0.0).rgb * strength : vec3(0.0);
}
