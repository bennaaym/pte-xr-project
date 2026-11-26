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

