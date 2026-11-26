# XR capability notes

Validated against Godot 4.7.2 and Godot OpenXR Vendors 5.1.0-stable source on 2026-11-24.

## Passthrough

The plugin exposes `OpenXRFbPassthroughExtension` as an engine singleton. Runtime code checks `is_passthrough_supported()` and the OpenXR interface's supported environment blend modes before enabling alpha-blended reconstruction passthrough. The project keeps an opaque fallback for desktop and unsupported runtimes.

The app launches in the virtual room. `XRRuntime.ViewMode` has three modes: virtual room, passthrough body (right **A** toggles it), and room passthrough (left **X** toggles it). A head-locked label shows the mode after each change. Room passthrough hides the opaque room shell, door, and rug while leaving furniture and props visible. All modes stay inside the app's OpenXR session.

## Passthrough body (Meta passthrough geometry)

The body mode keeps the opaque virtual room and shows the passthrough camera image only on proxy meshes for the user's body. `PassthroughBody` (a child of `XROrigin3D`) creates `OpenXRFbPassthroughGeometry` nodes with `enable_hole_punch` on:

- **Hands:** with hand tracking, a capsule per finger bone (sized from the tracked joint radii), a palm box, and a wrist capsule. With controllers, a hand-sized box around each grip pose.
- **Arms:** upper-arm and forearm capsules from two-bone IK between an estimated shoulder (offset from the head in its smoothed yaw frame) and the wrist.
- **Torso:** a box below the head.

**B** cycles hands, hands and arms (default), and upper body. Each proxy is about 1.2 cm larger than the tracked size, so the real edges stay inside the window.

The plugin only creates geometry instances once passthrough has started with a projected layer, so `XRRuntime` adds the proxies before it starts passthrough. Switching directly between body and room passthrough stops passthrough for 0.5 s first. The log line `[XR] Passthrough running, layer purpose N` reports the layer (2 = projected).

Proxies show the camera image wherever they are, even where there is no real body (for example between a bent arm's estimated bones). Real objects touching the body are not shown, and legs are not covered. Virtual furniture in front of a proxy hides it, because the hole-punch mesh is depth-tested.

The extension also exposes brightness/contrast/saturation and color-LUT filters. They are intentionally not applied in this milestone because that would begin the research contribution before a calibrated design exists.

## Environment depth

The enabled extension setting is `xr/openxr/extensions/meta/environment_depth`. Depth only runs during room passthrough, and only if `request_environment_depth` is enabled on `XRRuntime`. The passthrough body does not use depth. It uses:

- `OpenXRMetaEnvironmentDepthExtension.is_environment_depth_supported()`
- `OpenXRMetaEnvironmentDepthExtension.start_environment_depth()`
- `OpenXRMetaEnvironmentDepthExtension.is_environment_depth_started()`
- `OpenXRMetaEnvironmentDepthExtension.stop_environment_depth()`

`OpenXRMetaEnvironmentDepth` is parented to the XR camera so the depth image can populate Godot's depth buffer. Its reprojection remains at conservative plugin defaults. The low-resolution sensor and reprojection can cause boundary errors, particularly at floors and walls; tuning belongs in a later, headset-tested phase.

## Hand tracking

Core OpenXR hand tracking and the Meta hand mesh and aim extensions are enabled in project settings. The XR player reads the index and thumb tip positions from `/user/hand_tracker/left` and `/user/hand_tracker/right` to detect a pinch near movable props. Touch controllers use the `grip` action. Physical Quest verification is pending.

## RGB passthrough camera access

OpenXR passthrough (`XR_FB_passthrough`) is a compositor layer and does not provide application-readable images. Meta now exposes forward-facing RGB cameras on supported Quest 3/3S Horizon OS versions through Android Camera2 with privacy-sensitive runtime permissions. The installed Godot OpenXR Vendors 5.1.0 plugin contains no GDScript or OpenXR API for retrieving those RGB frames.

A future implementation therefore needs a small Android/Godot native bridge (Kotlin/Java, NDK, or a dedicated GDExtension/Android plugin) that:

1. Declares and requests the Meta headset-camera permission required by the target Horizon OS release.
2. Identifies passthrough cameras through Meta's Camera2 vendor metadata.
3. Streams frames and calibration/timestamp data into Godot without blocking rendering.
4. Defines privacy, retention, and user-consent behavior before collecting camera data.
5. Is tested against simultaneous OpenXR passthrough/depth use on the target firmware.

Do not assume the passthrough compositor image and Camera2 frames are pixel-aligned or synchronized. Calibration and latency must be measured on-device before using RGB for PTE color correction.

## Primary references

- Godot XR setup and renderer guidance: <https://docs.godotengine.org/en/stable/tutorials/xr/setting_up_xr.html>
- OpenXR Vendors Meta passthrough: <https://godotvr.github.io/godot_openxr_vendors/manual/meta/passthrough.html>
- OpenXR Vendors Meta environment depth: <https://godotvr.github.io/godot_openxr_vendors/manual/meta/environment_depth.html>
- OpenXR Vendors Meta hand tracking: <https://godotvr.github.io/godot_openxr_vendors/manual/meta/hand_tracking.html>
- Meta native passthrough Camera2 API: <https://developers.meta.com/vr/documentation/native/android/pca-native-overview/>

