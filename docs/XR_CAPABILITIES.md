# XR capability notes

Validated against Godot 4.7.2 and Godot OpenXR Vendors 5.1.0-stable source on 2026-11-24.

## Passthrough

The plugin exposes `OpenXRFbPassthroughExtension` as an engine singleton. Runtime code checks `is_passthrough_supported()` and the OpenXR interface's supported environment blend modes before enabling alpha-blended reconstruction passthrough. The project keeps an opaque fallback for desktop and unsupported runtimes.

The OpenXR session automatically enables mesh passthrough when supported. The room stays opaque outside the tracked hand, arm, and torso masks. The runtime restores opaque VR if the compositor layer fails to start.

## Hand tracking

Core OpenXR hand tracking and the Meta hand mesh and aim extensions are enabled in project settings. `OpenXRFbHandTrackingMesh` provides each skinned hand and `XRHandModifier3D` poses it. The hand mesh material opens the compositor layer inside the visible silhouette while respecting opaque virtual geometry. A hand is hidden if unobstructed tracking is unavailable. The XR player also uses the tracked index and thumb tips to detect pinches, and Touch controllers use the `grip` action.

## Upper-body tracking

Meta body tracking provides joint positions for the upper-arm and forearm capsules and the torso ellipsoid. Each proxy hides when its required joints are unavailable. The independent hand masks can still render when only hand tracking is available. The body proxies approximate the user's silhouette, so fit can vary with body shape, posture, and clothing.

For a Quest smoke test, launch the app, grant body tracking permission if prompted, and set down both controllers. Move each arm and look at your torso. Check that openings follow your body in both eyes, preserve the rest of the virtual room, and disappear when tracking is lost.

## PTE cutout edges

`materials/pte_body_cutout.gdshaderinc` computes how much of each proxy pixel shows the real body. `HandMeshPassthrough.cutout_mode` selects the edge treatment through the `PTE_*` global shader uniforms:

- **Hard** uses binary coverage from tracked meshes.
- **Soft** fades the rim with a narrower transition on hands to preserve thin fingers.
- **Dithered:** the Soft coverage is thresholded against interleaved gradient noise, so the edge becomes a binary stipple.

The cutout keeps the existing `blend_sub` trick. The shader outputs `ALPHA = sqrt(coverage)` and `ALBEDO = room * ALPHA`, so the layer keeps `1 - coverage` of the room as premultiplied color. A desktop GPU test on the Mobile renderer confirmed this math. If Soft edges show a dark fringe on the headset, set `HandMeshPassthrough.premultiplied_output` to false.

Two rendering details matter:

- **Buffer precision:** all three cutout modes keep the room's original Mobile render buffer. Its 2-bit alpha has four levels. Soft rounds to the nearest level before blending so RGB and alpha agree. This avoids stippled holes, but four alpha levels can still produce visible steps at edges. Dithered uses only the fully open and fully opaque levels.
- **Overlap:** the core pass (priority 126) claims fully covered pixels in the stencil buffer. The Soft rim pass (priority 127) claims each remaining pixel on its first partial contribution, so two rims cannot subtract opacity twice. Where partial rims differ, the first drawn rim supplies the feather. Hard and Dithered skip rim coverage.

Run the desktop GPU regression test with `godot --path . --xr-mode off --script res://tests/cutout_render_test.gd` using the Mobile renderer. It compares rendered alpha with one and two identical overlapping proxies, checks that Soft uses intermediate alpha, and compares opaque room RGB against the pre-passthrough baseline.

## Embodiment modes

Right-controller A toggles between PTE and Non-PTE. Neither mode requires environment depth.

The tracked proxies restrict the opening to their estimated shapes. Tracking and passthrough misalignment can still reveal real background at fingertips, especially in motion. Increasing `proxy_inflation` can reveal more background.

On-headset checks: compare Soft and Hard while opening/closing and rotating both hands, moving toward the switches, and holding a book. Check both eyes for missing fingers, background halos, wrist seams, and correct virtual-object occlusion. Dithered intentionally remains a stippled research condition. Automated rendering tests cannot establish real-hand/passthrough alignment or headset image quality.


## Hand cutout regression (December 2026)

Run `godot --path . --xr-mode off --script res://tests/hand_cutout_render_test.gd` with the Mobile renderer and a GPU display to check hand and torso coverage, uniform Soft edges and binary Dithered edges.

On the desktop NVIDIA GPU at 128 × 128 pixels, the original shaders failed seven assertions: background or missing depth erased the hand test shape in each mode, and the Soft patch contained randomly opaque pixels. The corrected shaders passed all cases: changing synthetic depth altered zero hand pixels, and the Soft patch had uniform alpha of approximately 0.667. The existing overlap/room-color regression also passed with zero measured overlap-alpha and opaque-room RGB differences. These are synthetic rendering checks, not Quest performance or hand-alignment measurements.

The fix keeps proxy inflation at zero and the original Mobile buffer. It changes the mask implementation, so earlier benchmark numbers should not be presented as measurements of this version. Rerun comparisons on the same fix revision before making performance or quality claims.

## RGB passthrough camera access

OpenXR passthrough (`XR_FB_passthrough`) is a compositor layer and does not provide application-readable images. Meta now exposes forward-facing RGB cameras on supported Quest 3/3S Horizon OS versions through Android Camera2 with privacy-sensitive runtime permissions. The installed Godot OpenXR Vendors 5.1.0 plugin contains no GDScript or OpenXR API for retrieving those RGB frames.

A future implementation therefore needs a small Android/Godot native bridge (Kotlin/Java, NDK, or a dedicated GDExtension/Android plugin) that:

1. Declares and requests the Meta headset-camera permission required by the target Horizon OS release.
2. Identifies passthrough cameras through Meta's Camera2 vendor metadata.
3. Streams frames and calibration/timestamp data into Godot without blocking rendering.
4. Defines privacy, retention, and user-consent behavior before collecting camera data.
5. Is tested alongside OpenXR passthrough on the target firmware.

Do not assume the passthrough compositor image and Camera2 frames are pixel-aligned or synchronized. Calibration and latency must be measured on-device before using RGB for PTE color correction.

## Primary references

- Godot XR setup and renderer guidance: <https://docs.godotengine.org/en/stable/tutorials/xr/setting_up_xr.html>
- OpenXR Vendors Meta passthrough: <https://godotvr.github.io/godot_openxr_vendors/manual/meta/passthrough.html>
- OpenXR Vendors Meta hand tracking: <https://godotvr.github.io/godot_openxr_vendors/manual/meta/hand_tracking.html>
- Meta native passthrough Camera2 API: <https://developers.meta.com/vr/documentation/native/android/pca-native-overview/>

