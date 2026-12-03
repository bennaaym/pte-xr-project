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
	// Match the Mobile room buffer's four alpha levels. Select between adjacent
	// levels with screen-space noise to soften the steps and keep RGB matched to alpha.
	float scaled_coverage = coverage * 3.0;
	float round_up = interleaved_gradient_noise(FRAGCOORD.xy) < fract(scaled_coverage) ? 1.0 : 0.0;
	coverage = (floor(scaled_coverage) + round_up) / 3.0;
	if (coverage == 0.0) {
		discard;
	}
	// blend_sub writes rgb = room - ALBEDO * ALPHA and alpha = 1 - ALPHA * ALPHA.
	// With ALPHA = sqrt(coverage) the layer keeps 1 - coverage of the room.
	float strength = sqrt(coverage);
	ALPHA = strength;
	ALBEDO = PTE_PREMULTIPLIED_OUTPUT ? textureLod(room_color, SCREEN_UV, 0.0).rgb * strength : vec3(0.0);
}
