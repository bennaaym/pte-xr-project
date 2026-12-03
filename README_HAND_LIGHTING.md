# Adaptive hand lighting in Pass-Through Embodiment

## Goal and scope

The original room can change its virtual lighting with the Neutral, Warm, and Cool switches. The real hands in the passthrough cutout still originate from a camera under physical room lighting. The improvement reduces that visible mismatch using a color adjustment driven by the **virtual light near the tracked hands**, including the default room before anyone presses a switch.

The reproduction and the color improvement are separate layers. The original hand and body masks still decide which pixels reveal real video and which show virtual geometry. The lighting addition adjusts the RGB values of the visible video using the Quest compositor. It does not replace the camera image with a hand model, rerun segmentation, modify the masks, or alter the lights and materials seen by the virtual camera.

**Expected behavior:** At the door in Neutral, hand appearance stays close to the camera feed. Moving into the warm light near the fireplace or reading lamp increases the warm tint without pressing a button. Warm and Cool bias the starting tint toward amber and blue respectively, while the nearby lights can strengthen or soften that bias.

## Code and signal flow

| File | Role |
|---|---|
| [scenes/Main.tscn](scenes/Main.tscn) | Owns the `PassthroughColor` node as a sibling of `RoomLighting` and `XRRuntime`. The feature runs from the regular Main scene. |
| [scripts/lighting/room_lighting_controller.gd](scripts/lighting/room_lighting_controller.gd) | Preserves the existing switch behavior and `preset_changed` signal. Adds `sample_light_color(world_position)` to read the key, fill, fireplace and reading lamp lights plus the environment's ambient color. |
| [scripts/xr/xr_runtime.gd](scripts/xr/xr_runtime.gd) | Starts color processing after the existing Meta passthrough layer reports that it has started. Supplies the `XROrigin3D` and `XRCamera3D`. Releases the color filter and its tables when the XR session stops. |
| [scripts/xr/passthrough_color_controller.gd](scripts/xr/passthrough_color_controller.gd) | Obtains hand sample positions, estimates the blend, smooths changes, and applies the RGB lookup tables through the Meta passthrough extension. |
| [tests/passthrough_color_test.gd](tests/passthrough_color_test.gd) | Exercises the real room-light sampling and color state with simulated hand positions and a fake compositor. |

When a wall switch changes the room, the lighting controller applies the new light colors and energies first, then emits `preset_changed`. The color controller responds to the signal and recalculates the target tint. During normal XR play it also samples continuously at a limited rate, so walking, moving the hands, or changing the light scene affects the tint with no switch interaction.

## 1. Find the samples in the room

For each unobstructed OpenXR hand tracker, the controller samples the palm, wrist, and three knuckles with valid tracked positions. It applies world scale and the XR reference frame, then converts the points to the room's world space using `XROrigin3D.to_global()`. This keeps the samples aligned when the player moves virtually or recenters.

Each point's weight falls toward the edge of the camera view and decreases with squared view depth. Off-screen and behind-camera points contribute nothing. Dividing by each hand's tracked point count keeps a hand from dominating just because more joints are tracked. This estimates screen prominence from joint positions. It does not measure the rendered silhouette area or occlusion by virtual objects. With no visible samples, the controller samples a point 25 cm below and 35 cm in front of the headset. The headset applies one RGB filter to the whole passthrough layer.

## 2. Estimate the local virtual light color

At world point `p`, start with the environment's ambient RGB and energy. Keep an ambient weight of at least `0.35` so a weak or distant local light does not dominate. Then, for each visible, enabled omni light with nonzero energy:

1. Compute `d = distance(p, light_position)` in metres. Ignore sources outside their configured range.
2. Fade contribution smoothly from half range to zero at full range: `range_fade = 1 - smoothstep(range/2, range, d)`.
3. Use `weight = light_energy × range_fade / (0.25 + d²)`. The denominator makes nearby lights more influential and prevents a singularity at the light position.
4. Compute the weighted RGB average including the ambient contribution.

The weights are a practical approximation for this scene. The sample does not trace shadows, estimate surface normals, or reproduce Godot's exact light evaluation. Reading the same light nodes that illuminate the room keeps the estimate connected to actual scene settings rather than to hard-coded location zones.

## 3. Turn the light estimate into a stable color adjustment

- **Temperature:** Convert sampled RGB to a signed warm/cool value using `red - blue`. A `0.06` neutral band prevents subtle white-balance differences from tinting the default room unnecessarily. Normalize positive values with the configured warm-light color and negative values with the cool-light color.
- **Preset and position:** Use preset anchors of `0` (Neutral), `+1` (Warm) and `-1` (Cool). Blend the preset and sampled temperature via **Local Influence** (default `0.65`). In Warm or Cool, apply **Preset Tint Floor** (default `0.10`) in the chosen direction before applying **Tint Strength** (default `0.65`). A floor of zero lets local light bring either preset to neutral.
- **Smoothing:** Sample about ten times per second. Interpolate the displayed tint toward the latest target with exponential smoothing, using a factor of `1 - exp(-3 × dt / duration)`. The default **Transition Seconds** value of `0.35` gets within about 5% of a stationary target over that time. A new target can arrive during an existing transition without resetting the displayed tint.
- **Update budget:** Limit compositor style updates to at most 30 per second and skip insignificant changes (less than `0.008`). Steady lighting does not keep sending duplicate styles. A near-zero tint disables the filter, leaving the original passthrough colors.

## 4. Apply the tint through OpenXR

The bundled OpenXR Vendors plugin exposes `OpenXRFbPassthroughExtension` and Meta's `XR_META_passthrough_color_lut`. After checking that the passthrough layer is running, supports color, and reports a usable lookup-table resolution, the controller creates a warm and a cool **RGB lookup table (LUT)** once per XR session.

Each table samples an RGB cube at up to `16 × 16 × 16` entries. The Godot image is a horizontal strip (`N² × N`): blue selects the slice, red selects the column within it, and green selects the row. Each entry blends the input color toward the preset RGB gains using `4 × luma × (1 − luma)`. The adjustment peaks in the midtones and fades toward black and white to retain more shadow and highlight color.

Each update selects the warm or cool table based on the sign of the smoothed tint and sends its magnitude as the runtime blend weight between the original and mapped colors. The tables are reused as the user walks or switches modes.

Desktop mode starts with the normal virtual scene. Missing passthrough color support leaves ordinary passthrough active. Transient passthrough pauses suspend style updates and reapply the current tint after resume; normal session shutdown resets the filter and releases the tables.

References: [Godot OpenXR Vendors passthrough API](https://godotvr.github.io/godot_openxr_vendors/api/class_openxrfbpassthroughextension.html), [bundled version's LUT image conversion](https://github.com/GodotVR/godot_openxr_vendors/blob/5.1.0-stable/plugin/src/main/cpp/classes/openxr_meta_passthrough_color_lut.cpp).

## Tuning in Godot

Open `Main.tscn`, select **Main → PassthroughColor**, and use the Inspector. Redeploy with Godot's **Remote Deploy** after changing these values.

| Setting | Default | What to change |
|---|---:|---|
| Enabled | On | Turn off for a baseline run with the same virtual room, cutout and camera feed. |
| Tint Strength | 0.65 | Reduce if skin looks too colored. Raise only after comparing against the baseline. |
| Local Influence | 0.65 | Increase for more influence from position. At zero, color responds only to the switches. |
| Preset Tint Floor | 0.10 | Lower to let local lighting soften Warm or Cool. Set to 0.25 for the previous floor. |
| Transition Seconds | 0.35 | Increase if moving between lights feels abrupt. Set to zero for the next eligible update without smoothing. |

## Verification and reproducible headset check

The local tests exercise desktop startup, the existing room smoke tests, RGB mapping, warm/cool switching, rapid retargeting, neutral restoration, location-based adaptation near both local lights, two-hand averaging, a headset fallback during tracking loss, pause/resume, and unsupported runtimes. Simulated tests check routing and color math; they do not measure Quest image quality or frame time.

1. In Godot, use **Remote Deploy → Quest 3**. Pressing the regular **Play** button on a Mac previews the room and switch lighting, but cannot display the Quest camera feed.
2. Start near the door in **Neutral**. Look at a raised hand. Compare the same hand near the fireplace and then under the reading lamp. Return to the door; the tint should ease back toward natural.
3. At the same spot near the door, switch from **Neutral → Warm → Cool → Neutral**. Check for amber and blue in the appropriate modes, no jumps when switching quickly, and no loss of detail. Repeat near the fireplace; Cool should remain blue but be less pronounced.
4. Hold a virtual book while switching presets. Check both eyes and verify the book and room still occlude the hand as before, and that the cutout outline tracks the hand. Try lowering one hand and bringing it back.
5. Compare three builds on the same headset: **Enabled** off, the previous adaptive tint from commit `060960f`, and the updated tint. Keep the physical lighting, pose, room location, and switch setting consistent. In Neutral, place one hand near the fireplace and one farther away, then move one hand to the edge of view. Record color match, skin detail in shadows and highlights, transition comfort, and CPU/GPU frame time if available.

## Limits

The improvement estimates the **warm-to-cool color of the configured room lights**. It does not reconstruct the lighting on physical skin, independently tint each hand, reproduce shadows or directional highlights, or recover camera color lost to exposure and the physical room's illumination. Any real pixels revealed through the same compositor layer share the tint, including arms or torso if visible. The warm/cool calibration suits this room's light palette; a different palette may warrant additional color tables and a different mixing strategy.
