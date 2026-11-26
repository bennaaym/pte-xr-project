// Pass-Through Embodiment (PTE) depth cutout, after Waldow et al.
// ("Investigating the Impact of Video Pass-Through Embodiment", TVCG 2025;
// "Evaluating Cutout Rendering Techniques for PTE", TVCG 2026).
//
// Every room shader includes this file and wraps fragment() in
// PTE_FRAGMENT_BEGIN / PTE_FRAGMENT_END. Unless PTE_CUTOUT is defined, both
// macros are empty and no Meta global uniform is referenced, so the editor and
// desktop builds compile the plain shader. PTECutoutController builds the
// PTE_CUTOUT variants at runtime, only once Meta environment depth is running.
//
// Per fragment, the real-world depth from XR_META_environment_depth is compared
// with the virtual surface depth. Where a real surface is closer, the virtual
// fragment is removed so the passthrough camera image shows through. To keep
// this to the user's own body, real points are only accepted inside a vertical
// cylinder around the head (PTE_BODY_RADIUS) and in front of the virtual
// surface by more than PTE_DEPTH_BIAS, which keeps the real floor hidden.

#ifdef PTE_CUTOUT

#ifdef PTE_SOFT
render_mode depth_prepass_alpha;
#endif

// Registered by the Godot OpenXR Vendors plugin (5.1.0) while the Meta
// environment-depth extension is enabled. Declarations match the plugin's own
// occlusion shader.
global uniform highp sampler2DArray META_ENVIRONMENT_DEPTH_TEXTURE : filter_nearest, repeat_disable, hint_default_black;
global uniform highp vec2 META_ENVIRONMENT_DEPTH_TEXEL_SIZE;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_FROM_CAMERA_PROJECTION_LEFT;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_FROM_CAMERA_PROJECTION_RIGHT;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_TO_CAMERA_PROJECTION_LEFT;
global uniform highp mat4 META_ENVIRONMENT_DEPTH_TO_CAMERA_PROJECTION_RIGHT;

// Registered by PTECutoutController.
global uniform int PTE_CUTOUT_MODE; // 0 off, 1 hard, 2 soft, 3 dithered, 4 depth debug,
// 5 real distance, 6 real distance without the origin correction
global uniform float PTE_BODY_RADIUS;
global uniform float PTE_DEPTH_BIAS;
global uniform float PTE_EDGE_SOFTNESS;
global uniform float PTE_DITHER_CUTOFF;
global uniform float PTE_DITHER_SPREAD;
// XRServer.world_origin (the XROrigin3D transform) and its inverse, set every
// frame. On Quest, the plugin's FROM/TO_CAMERA matrices place the depth sensor
// in tracking space but the eye in world space, so with the XR origin away from
// the world origin (2.3 m here) real points were off by that offset. The
// matrices below undo it; with the origin at the world origin they are identity.
global uniform mat4 PTE_WORLD_ORIGIN;
global uniform mat4 PTE_WORLD_ORIGIN_INV;

const float PTE_BAYER_4X4[16] = float[](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
);

// Mode 6 skips the origin correction so both variants can be compared on device.
mat4 pte_origin() {
	return PTE_CUTOUT_MODE == 6 ? mat4(1.0) : PTE_WORLD_ORIGIN;
}

mat4 pte_origin_inv() {
	return PTE_CUTOUT_MODE == 6 ? mat4(1.0) : PTE_WORLD_ORIGIN_INV;
}

// UV in Meta's depth map for this fragment's view ray.
vec2 pte_depth_uv(vec3 vertex, mat4 projection, mat4 inv_projection, mat4 view_matrix, mat4 inv_view, mat4 camera_to_depth) {
	vec4 clip = projection * vec4(vertex, 1.0);
	vec4 near_point = inv_projection * vec4(clip.xy / clip.w, 1.0, 1.0);
	vec4 tracking_point = view_matrix * pte_origin_inv() * inv_view * near_point;
	vec4 depth_clip = camera_to_depth * projection * tracking_point;
	return depth_clip.xy / depth_clip.w * 0.5 + 0.5;
}

// Real surface position in this eye's view space; w is 0 without a depth sample.
vec4 pte_real_view_position(vec2 depth_uv, mat4 depth_to_camera, mat4 inv_projection, mat4 view_matrix, mat4 inv_view, int view) {
	if (any(lessThan(depth_uv, vec2(0.0))) || any(greaterThan(depth_uv, vec2(1.0)))) {
		return vec4(0.0);
	}
	float depth = texture(META_ENVIRONMENT_DEPTH_TEXTURE, vec3(depth_uv, float(view))).r;
	if (depth == 0.0) {
		return vec4(0.0);
	}
	vec4 camera_clip = depth_to_camera * vec4(depth_uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
	vec4 view_position = view_matrix * pte_origin() * inv_view * (inv_projection * camera_clip);
	return vec4(view_position.xyz / view_position.w, 1.0);
}

// Horizontal distance from the eye to a view-space point (rotation only; the eye
// is the view-space origin).
float pte_horizontal_distance(vec3 view_point, mat4 inv_view) {
	return length((mat3(inv_view) * view_point).xz);
}

// Depth debug view (mode 4), from the centre tap only:
// blue = outside Meta's depth map, red = no depth sample,
// grey = real distance (white near, black at 4 m or more),
// green = would be cut (real body in front), yellow to magenta = in front but
// outside the body cylinder (magenta = 2 m or more beyond it).
vec3 pte_debug_color(vec3 vertex, mat4 projection, mat4 inv_projection, mat4 view_matrix, mat4 inv_view, int view) {
	bool right = view == 1;
	mat4 camera_to_depth = right ? META_ENVIRONMENT_DEPTH_FROM_CAMERA_PROJECTION_RIGHT : META_ENVIRONMENT_DEPTH_FROM_CAMERA_PROJECTION_LEFT;
	mat4 depth_to_camera = right ? META_ENVIRONMENT_DEPTH_TO_CAMERA_PROJECTION_RIGHT : META_ENVIRONMENT_DEPTH_TO_CAMERA_PROJECTION_LEFT;
	vec2 depth_uv = pte_depth_uv(vertex, projection, inv_projection, view_matrix, inv_view, camera_to_depth);
	if (any(lessThan(depth_uv, vec2(0.0))) || any(greaterThan(depth_uv, vec2(1.0)))) {
		return vec3(0.0, 0.2, 1.0);
	}
	vec4 real = pte_real_view_position(depth_uv, depth_to_camera, inv_projection, view_matrix, inv_view, view);
	if (real.w == 0.0) {
		return vec3(1.0, 0.0, 0.0);
	}
	if (PTE_CUTOUT_MODE >= 5) {
		// Real distance from the eye in bands, independent of the virtual room.
		float d = length(real.xyz);
		if (d < 0.4) return vec3(1.0);
		if (d < 0.8) return vec3(0.0, 1.0, 0.0);
		if (d < 1.5) return vec3(1.0, 0.9, 0.0);
		if (d < 2.5) return vec3(0.0, 0.9, 1.0);
		if (d < 3.5) return vec3(1.0, 0.0, 1.0);
		return vec3(0.3, 0.0, 0.5);
	}
	float real_distance = -real.z;
	if (-vertex.z - real_distance > PTE_DEPTH_BIAS) {
		float from_head = pte_horizontal_distance(real.xyz, inv_view);
		// Outside the body cylinder: yellow just past the radius, magenta 2 m or more beyond it.
		return from_head < PTE_BODY_RADIUS ? vec3(0.0, 1.0, 0.0) : mix(vec3(1.0, 0.9, 0.0), vec3(1.0, 0.0, 1.0), clamp((from_head - PTE_BODY_RADIUS) / 2.0, 0.0, 1.0));
	}
	return vec3(1.0 - clamp(real_distance / 4.0, 0.0, 1.0));
}

// Visibility of the virtual fragment: 1 keeps it, 0 shows passthrough.
float pte_visibility(vec3 vertex, mat4 projection, mat4 inv_projection, mat4 view_matrix, mat4 inv_view, int view, vec2 frag_coord) {
	if (PTE_CUTOUT_MODE == 0 || PTE_CUTOUT_MODE >= 4) {
		return 1.0;
	}
	bool right = view == 1; // VIEW_RIGHT; the constant is not visible in helper functions
	mat4 camera_to_depth = right ? META_ENVIRONMENT_DEPTH_FROM_CAMERA_PROJECTION_RIGHT : META_ENVIRONMENT_DEPTH_FROM_CAMERA_PROJECTION_LEFT;
	mat4 depth_to_camera = right ? META_ENVIRONMENT_DEPTH_TO_CAMERA_PROJECTION_RIGHT : META_ENVIRONMENT_DEPTH_TO_CAMERA_PROJECTION_LEFT;

	vec2 depth_uv = pte_depth_uv(vertex, projection, inv_projection, view_matrix, inv_view, camera_to_depth);
	float virtual_distance = -vertex.z;

	// A centre tap plus four diagonal taps give the soft edge gradient that
	// Meta's preprocessed depth provides (paper condition CO-S).
	vec2 taps[5] = vec2[](vec2(0.0), vec2(-0.75, -0.75), vec2(0.75, -0.75), vec2(-0.75, 0.75), vec2(0.75, 0.75));
	float passthrough = 0.0;
	for (int i = 0; i < 5; i++) {
		vec4 real = pte_real_view_position(depth_uv + taps[i] * META_ENVIRONMENT_DEPTH_TEXEL_SIZE, depth_to_camera, inv_projection, view_matrix, inv_view, view);
		if (real.w == 0.0) {
			continue;
		}
		float body = 1.0 - smoothstep(PTE_BODY_RADIUS * 0.85, PTE_BODY_RADIUS, pte_horizontal_distance(real.xyz, inv_view));
		float in_front = smoothstep(PTE_DEPTH_BIAS, PTE_DEPTH_BIAS + PTE_EDGE_SOFTNESS, virtual_distance + real.z);
		passthrough += body * in_front;
	}
	float visibility = 1.0 - passthrough / 5.0;

	if (PTE_CUTOUT_MODE == 1) {
		// CO-H: binary mask from the soft value.
		return step(0.5, visibility);
	}
	if (PTE_CUTOUT_MODE == 3) {
		// CO-D: o' = (o - (c - s/2)) / s, discarded where o' <= Bayer(x, y).
		float remapped = (visibility - (PTE_DITHER_CUTOFF - PTE_DITHER_SPREAD * 0.5)) / PTE_DITHER_SPREAD;
		ivec2 cell = ivec2(mod(frag_coord, 4.0));
		float threshold = (PTE_BAYER_4X4[cell.y * 4 + cell.x] + 0.5) / 16.0;
		return remapped > threshold ? 1.0 : 0.0;
	}
	// CO-S: alpha gradient.
	return visibility;
}

#define PTE_FRAGMENT_BEGIN float pte_visible = pte_visibility(VERTEX, PROJECTION_MATRIX, INV_PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, VIEW_INDEX, FRAGCOORD.xy); if (pte_visible <= 0.0) { discard; }

#define PTE_DEBUG_OUTPUT if (PTE_CUTOUT_MODE >= 4) { ALBEDO = pte_debug_color(VERTEX, PROJECTION_MATRIX, INV_PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, VIEW_INDEX); }

#ifdef PTE_SOFT
#define PTE_FRAGMENT_END PTE_DEBUG_OUTPUT ALPHA = pte_visible;
#else
#define PTE_FRAGMENT_END PTE_DEBUG_OUTPUT
#endif

#else

#define PTE_FRAGMENT_BEGIN
#define PTE_FRAGMENT_END

#endif
