shader_type spatial;
// Rim pass: blends the partial-coverage edge of Soft cutouts. Runs after every core pass
// (higher render_priority). Core pixels take precedence, then the first rim
// fragment claims each remaining pixel so overlapping rims cannot double-subtract.
render_mode unshaded, fog_disabled, shadows_disabled, cull_back, depth_draw_never, blend_sub, world_vertex_coords;
stencil_mode read, write, compare_not_equal, 1;

#include "res://materials/pte_body_cutout.gdshaderinc"


void fragment() {
	if (PTE_CUTOUT_MODE != MODE_SOFT) {
		discard;
	}
	float coverage = cutout_coverage(NORMAL, VIEW, CAMERA_POSITION_WORLD, VIEW_INDEX == VIEW_MONO_LEFT, float(VIEW_INDEX), FRAGCOORD.xy);
	if (coverage <= 0.0 || coverage >= 1.0) {
		discard;
	}
	// The Mobile room buffer has four alpha levels. Round deterministically so
	// Soft does not punch noisy holes in fingers or sleeves. Dithered remains
	// the explicit stippled condition. Keep RGB subtraction matched to alpha.
	coverage = floor(coverage * 3.0 + 0.5) / 3.0;
	if (coverage == 0.0) {
		discard;
	}
	// blend_sub writes rgb = room - ALBEDO * ALPHA and alpha = 1 - ALPHA * ALPHA.
	// With ALPHA = sqrt(coverage) the layer keeps 1 - coverage of the room.
	float strength = sqrt(coverage);
	ALPHA = strength;
	ALBEDO = PTE_PREMULTIPLIED_OUTPUT ? textureLod(room_color, SCREEN_UV, 0.0).rgb * strength : vec3(0.0);
}
