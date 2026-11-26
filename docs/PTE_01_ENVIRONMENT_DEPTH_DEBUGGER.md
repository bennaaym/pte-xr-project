# PTE-01 — Environment Depth and Cutout Debugger

## Verified project interfaces

- Godot: **4.7.2-stable** (`ed1daf0bf`).
- Godot OpenXR Vendors: **5.1.0-stable**, identified from the bundled changelog and its Godot 4.6+ GDExtension configuration.
- Renderer: Godot Mobile/Vulkan with OpenXR multiview.
- Extension setting: `xr/openxr/extensions/meta/environment_depth=true`.
- Export: Meta loader, Quest 3, arm64, passthrough enabled. The Meta export plugin adds `com.oculus.permission.USE_SCENE`; the generated debug manifest was checked after export.

The implementation uses the plugin's documented shader globals:

- `META_ENVIRONMENT_DEPTH_AVAILABLE`
- stereo `META_ENVIRONMENT_DEPTH_TEXTURE` (`sampler2DArray`)
- `META_ENVIRONMENT_DEPTH_TEXEL_SIZE`
- left/right depth projection-view matrices and their inverses

`VIEW_INDEX` selects the matching texture layer and matrices. The shader undoes the XR origin transform and reference-frame recentering before projecting into the depth camera. It compares real and virtual distances from the eye in OpenXR play space. Missing frames, out-of-bounds UVs, and depth endpoint values are rejected.

Official reference: [Meta Environment Depth](https://godotvr.github.io/godot_openxr_vendors/manual/meta/environment_depth.html).

## Modes and controls

The panel starts in mode 0. Modes 1–4 request environment depth and reconstruction passthrough. Modes 5–6 use reconstruction passthrough with tracked mesh masks.

| Mode | Result |
| --- | --- |
| 0 | Normal opaque VR room |
| 1 | Environment distance as grayscale; black means unavailable/invalid |
| 2 | Binary selection mask |
| 3 | Bright-green selected pixels over the preserved room |
| 4 | PTE cutout revealing compositor passthrough |
| 5 | Passthrough through tracked hand meshes |
| 6 | Passthrough through tracked hand meshes, arm capsules, and a torso mesh |

Mask, overlay, and PTE compile the same `select_virtual_pixel()` function from `materials/pte_depth_selection.gdshaderinc`. The built-in `OpenXRMetaEnvironmentDepth` node remains present for future experiments but is hidden, so it cannot populate Godot's depth buffer and reject fragments ahead of the debug passes.

Controls:

- Right Touch **A**, or keyboard **M**: next mode. Keyboard **0–6** selects directly.
- Right thumbstick up/down, or arrow up/down: maximum cutout distance.
- Right thumbstick left/right, or arrow left/right: depth bias.
- Right Touch **B**, or **R**: reset distance, bias, and filtering.
- **F**: nearest, bilinear, or 3×3 PCF-majority filtering.
- **P**: show/hide the floating panel.
- In mode 1, click the right thumbstick or press **T** to switch between reprojected depth and the sensor texture. The sensor view skips reprojection, filtering, and the cutout limit. Nearby measurements appear brighter and black indicates unavailable depth.

Maximum distance is an experimental debugging filter. The default of 0.75 m limits cutouts to nearby surfaces, which helps keep the physical floor and furniture out of view. Any real object within that limit can still be selected if it is in front of the virtual fragment. Positive bias requires a larger separation before selection.

### Hand mesh experiment

Mode 5 uses the vendor's `OpenXRFbHandTrackingMesh` and Godot's `XRHandModifier3D` for each hand. The skinned meshes mask the live reconstruction layer, with opaque virtual geometry and a backdrop covering the rest of the view. The hand mask respects the depth of opaque virtual objects. It shows passthrough inside the tracked silhouette, so errors in tracking or mesh fit can reveal small amounts of the real background along its edge.

The installed Vendors 5.1.0 source passes an index count to `xrCreateTriangleMeshFB` as the triangle count. Mode 5 uses the skinned meshes in Godot's renderer to avoid that native geometry submission. [Vendor source](https://github.com/GodotVR/godot_openxr_vendors/blob/5.1.0-stable/plugin/src/main/cpp/extensions/openxr_fb_passthrough_extension.cpp#L443-L460) · [OpenXR triangle mesh specification](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrTriangleMeshCreateInfoFB.html)

On Quest, select Mode 5, put down both controllers, and wait for the panel to report tracked hands. Move each hand separately, then take a slow step while keeping your hands in view. Check that the openings follow the hands in both eyes, that the room stays opaque outside them, and that openings disappear when tracking is lost.

Mode 6 adds conservative arm capsules and an ellipsoid for the torso. The proxies use Meta's `/user/body_tracker` joint positions and the same passthrough material as the hands. Grant body tracking permission if prompted. Test each arm and look down at your shirt. Verify that the fit leaves the room opaque outside the body, especially at the shoulders, elbows, and wrists. The panel reports which parts have valid tracking data. Pick up the right controller and press A from Mode 6 to return to Mode 0.

## Validation performed

- `--headless --editor --path . --quit`: project import, scene load, GDScript parse, and shader compilation.
- `--headless --path . --script tests/smoke_test.gd`: desktop fallback and existing room interactions.
- Quest debug APK export to `builds/pte-xr-quest3.apk`.

Headless Windows logs report the expected absence of an active OpenXR runtime and then use desktop fallback. This does not validate the Meta extension.

## Required physical-headset test

These checks remain manual and must not be marked verified until run on a Quest 3:

1. Grant the Scene permission when prompted. Confirm the panel says `Provider started`, then check mode 1 for visible depth. The panel reports provider state and the shader checks frame availability separately.
2. Inspect mode 1 in both eyes while moving the head; confirm depth is spatially stable and invalid areas are black.
3. Place a hand or physical object in front of virtual furniture. Confirm modes 2, 3, and 4 select exactly the same silhouette.
4. Check stereo at near edges and during head motion. Watch for per-eye mismatch, reprojection wobble, or a one-frame depth lag.
5. Sweep maximum distance and positive/negative bias. Confirm reset returns to 0.75 m, +0.020 m, and bilinear filtering.
6. Confirm mode 0 stops depth, disables passthrough, restores the opaque room, and preserves interaction and lighting.
7. Record FPS for nearest, bilinear, and PCF modes.

## Known limitations

- Quest behavior is **not verified** until the checklist above is completed on-device.
- The depth sensor is lower resolution and lower frequency than display rendering. Edge stair-stepping, temporal lag, and reprojection artifacts are expected.
- Reprojected mode 1 samples a distant point on each eye ray independently of virtual geometry. Modes 2–4 project the virtual fragment, so parallax can still shift near depth discontinuities.
- PTE uses a late subtractive full-screen pass to clear selected projection-layer color/alpha. Its compositor result must be confirmed on Quest; renderer or runtime alpha behavior cannot be proven by a headless test.
- The upper-body proxies approximate physical contours. Fit may vary with body shape, posture, or clothing. Legs, RGB segmentation, and color correction remain outside this experiment.
