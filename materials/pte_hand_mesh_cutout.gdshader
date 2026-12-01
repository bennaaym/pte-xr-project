shader_type spatial;
// Core pass: opens the passthrough layer wherever a tracked proxy fully shows the body.
// world_vertex_coords keeps the proxy inflation metric on scaled capsules and skinned hands.
render_mode unshaded, fog_disabled, shadows_disabled, cull_back, depth_draw_never, blend_sub, world_vertex_coords;
// Hand, arm and torso proxies overlap. Each fully covered pixel is claimed once, and the
// rim pass (next_pass) skips claimed pixels so an inner rim cannot leave a seam.
stencil_mode read, write, compare_not_equal, 1;

#include "res://materials/pte_body_cutout.gdshaderinc"


void fragment() {
	float coverage = cutout_coverage(NORMAL, VIEW, CAMERA_POSITION_WORLD, VIEW_INDEX == VIEW_MONO_LEFT, float(VIEW_INDEX), FRAGCOORD.xy);
	if (coverage < 1.0) {
		// Partial pixels belong to the rim pass. Discarding keeps the stencil open.
		discard;
	}
	// blend_sub writes rgb = room - ALBEDO * ALPHA and alpha = 1 - ALPHA * ALPHA.
	// With ALPHA = sqrt(coverage) the layer keeps 1 - coverage of the room.
	float strength = sqrt(coverage);
	ALPHA = strength;
	ALBEDO = PTE_PREMULTIPLIED_OUTPUT ? textureLod(room_color, SCREEN_UV, 0.0).rgb * strength : vec3(0.0);
}
