// Shared proxy fit and edge coverage for both cutout passes.

// Driven by HandMeshPassthrough. Declared in project.godot.
global uniform int PTE_CUTOUT_MODE;
global uniform float PTE_PROXY_INFLATION;
global uniform bool PTE_PREMULTIPLIED_OUTPUT;

uniform sampler2D room_color : hint_screen_texture, filter_nearest, repeat_disable;
uniform float silhouette_inset = 0.0;
uniform bool panel_clearance = false;
uniform mat4 world_to_panel;
// Soft and dithered proxy edges ramp coverage over this range of |N.V|.
uniform float mesh_edge_softness : hint_range(0.05, 1.0) = 0.45;
const int MODE_HARD = 0;
const int MODE_SOFT = 1;
const int MODE_DITHERED = 2;


void vertex() {
	VERTEX += normalize(NORMAL) * (PTE_PROXY_INFLATION - silhouette_inset);
	// Bias only hand depth near the three lighting rockers. Preserve the
	// projected silhouette and fade back to normal occlusion at the edges.
	Z_CLIP_SCALE = 1.0;
	if (panel_clearance) {
		vec3 p = abs((world_to_panel * vec4(VERTEX, 1.0)).xyz);
		vec3 outside = max(p - vec3(0.31, 0.11, 0.08), vec3(0.0));
		Z_CLIP_SCALE = mix(0.94, 1.0, smoothstep(0.0, 0.06, length(outside)));
	}
}


float interleaved_gradient_noise(vec2 pixel) {
	return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}


float cutout_coverage(vec3 normal, vec3 view, vec2 pixel) {
	int mode = clamp(PTE_CUTOUT_MODE, MODE_HARD, MODE_DITHERED);
	float coverage = 1.0;
	if (mode != MODE_HARD) {
		// |N.V| falls to zero at the proxy silhouette, giving a feathered rim.
		coverage = smoothstep(0.0, mesh_edge_softness, abs(dot(normalize(normal), normalize(view))));
	}
	if (mode == MODE_DITHERED) {
		// A stable high-frequency threshold turns partial coverage into a binary stipple.
		coverage = coverage > interleaved_gradient_noise(pixel) ? 1.0 : 0.0;
	}
	return clamp(coverage, 0.0, 1.0);
}
