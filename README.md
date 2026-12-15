# Pass-Through Embodiment (PTE)

This Godot project is a test environment for Pass-Through Embodiment research on Meta Quest 3. The furnished fireplace room runs on desktop and in immersive VR. It has movable props, a working whiteboard, and three lighting presets.

## Prerequisites

- **Desktop:** Godot **4.7.2 stable**. OpenXR Vendors **5.1.0-stable** is included in `addons/godotopenxrvendors`. The Godot editor is enough to run the room on desktop.
- **Quest 3:** A headset in Developer Mode, a USB data cable, **OpenJDK 17**, the **Android SDK** with Platform Tools (`adb`), and the matching **Godot 4.7.2 export templates**. On Windows, install the Meta ADB driver for USB deployment. [Godot Android setup](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_for_android.html) · [Meta device setup](https://developers.meta.com/vr/documentation/native/android/mobile-device-setup/)

## Desktop mode

Import `project.godot` and press **F5**. Godot uses desktop mode when OpenXR is unavailable. To force desktop mode, run `godot --path . --xr-mode off` using your Godot executable.

- **Move:** WASD to walk, mouse to look, Shift to sprint, and Esc to release or recapture the mouse.
- **Props:** Aim at a movable book or mug and press **E** or left-click to pick it up. Press again to drop it.
- **Whiteboard:** Pick up the marker or eraser, then aim at the board and hold left-click. Aim at the tray and press **E** to return the tool.
- **Lights:** Aim at a switch by the door opposite the fireplace and press **E** or click. Only the selected preset is lit.
- **Cutout edge:** The **Hard / Soft / Dithered** panel on the other side of the door selects the PTE boundary treatment. It only changes what you see in XR passthrough.

## XR mode on Meta Quest 3

1. In Godot, open **Editor → Editor Settings → Export → Android** and set the Java SDK and Android SDK paths.
2. Install the matching templates under **Editor → Manage Export Templates**, then select **Project → Install Android Build Template**. [Godot Gradle setup](https://docs.godotengine.org/en/4.7/tutorials/export/android_gradle_build.html)
3. Enable Developer Mode, connect the Quest by USB, and accept the USB debugging prompt in the headset. Run `adb devices` and check that the headset is listed as `device`. If `adb` is unavailable in your terminal, run it from the Android SDK's `platform-tools` folder. [Meta sideloading guide](https://developers.meta.com/vr/documentation/android-apps/enable-developer-mode/)
4. In **Project → Export**, select **Meta Quest 3**. Keep **Gradle Build**, the **Meta plugin**, and **arm64-v8a** enabled. Use Godot's one-click deploy, or export a debug APK to `builds/pte-xr-quest3.apk` and install it with `adb install -r builds/pte-xr-quest3.apk`.
5. To launch a sideloaded APK, open **Library → Unknown Sources → PTE XR Research** on the headset. [Meta sideloading guide](https://developers.meta.com/vr/documentation/android-apps/enable-developer-mode/)

Use the left thumbstick to walk around the 5 × 5 m room. Aim the dot at a prop within 2.5 m, hold the side grip or index trigger to carry it, then release to drop it. With bare hands, pinch near a prop. Touch the board with a tool to write or erase, and release it near the tray to return it. Aim and pull the trigger or pinch near a wall switch to change the lighting.

Upper-body mesh passthrough starts automatically on supported headsets. Grant body tracking permission if prompted and put down the controllers for bare-hand tracking. Live passthrough appears inside the tracked hand, arm, and torso masks, and the rest of the room stays virtual.

Press **A on the right controller** to toggle between **PTE** (tracked hand and body cutouts) and **Non-PTE** (opaque virtual room). XR starts in PTE when available. The lower readout shows the active mode. Desktop stays in Non-PTE.

The **Hard**, **Soft**, and **Dithered** switches independently control edge rendering. Soft is the default. Adjust **Arm Thickness** on the root of `scenes/xr/UpperBodyMask.tscn` for the wearer's build. The slim default is 0.82 and the original width is 1.0.

## Progress

- The furnished room supports desktop and XR input, prop pickup and drop, a whiteboard, and three lighting presets.
- Upper-body mesh passthrough uses the Quest compositor, skinned hand meshes, and body-tracked arm and torso geometry. [XR capability notes](docs/XR_CAPABILITIES.md)

## Passthrough color matching

The existing Neutral / Warm / Cool switches also drive the Quest's real-body passthrough color. The tint adapts to the virtual lights around the hands, including the fireplace and reading lamp in the default neutral room. Neutral is nearly natural away from colored light; Warm stays amber and Cool stays blue. See [Adaptive Hand Lighting](README_HAND_LIGHTING.md) for the implementation and evaluation details.

Select **Main -> PassthroughColor** in the editor to adjust **Tint Strength** (default 0.65), **Local Influence** (0.65), **Transition Seconds** (0.35), or turn **Enabled** off for a comparison. Redeploy after editing; changes in the editor do not change an already-installed app.

The Quest compositor blends the camera image with one of two cached RGB lookup tables. The current cutout geometry still determines where passthrough is visible. The color adjustment is shared by the visible camera pixels; it does not recolor the virtual room. Unsupported runtimes retain normal passthrough.

### Local checks

Use your Godot executable (on this Mac: `/Applications/Godot.app/Contents/MacOS/Godot`):

```sh
godot --headless --xr-mode off --editor --path . --quit
godot --headless --xr-mode off --path . --script res://tests/passthrough_color_test.gd
godot --headless --xr-mode off --path . --script res://tests/smoke_test.gd
godot --headless --xr-mode off --path . --quit-after 120
```

The color tests use simulated hand positions and a fake compositor to verify color mapping, all three switches, movement between lights, tracking fallback, and session cleanup. They do not prove on-device rendering. In the Quest, try Neutral -> Warm -> Cool -> Neutral while looking at your hands and holding a book. In Neutral, compare your hands near the fireplace, reading lamp, and door. Look for `[PTE Color] Adaptive passthrough lighting ready.` in the output; an unsupported-LUT warning means the headset remains untinted.

### Run on Quest 3 from Godot

1. Open **Pass-Through Embodiment** in Godot. If prompted about external changes to `Main.tscn`, reload the saved scene. The **PassthroughColor** node under **Main** identifies the updated scene.
2. Connect the Quest 3 with a USB data cable. Keep Developer Mode enabled, unlock the headset, and accept the USB debugging prompt if it appears.
3. In **Project -> Export**, confirm that **Meta Quest 3** is marked **Runnable**. Keep Gradle Build, the Meta plugin, and arm64 enabled. The Android SDK, export templates, and project build template are already set up in the checkout used to build the APK.
4. Click the **Remote Deploy** button near the top-right Play controls and select the Quest 3. Godot builds, installs, and launches the app. If the Quest is missing from the list, check the cable and the USB debugging prompt. No Terminal command is needed.
5. In the headset, try the **Neutral -> Warm -> Cool -> Neutral** wall switches. To open the app again later, go to **Library -> Unknown Sources -> PTE XR Research**.

The regular **Play** button runs the desktop preview on the Mac. Use **Remote Deploy** to see live headset passthrough. To save an APK without deploying, use **Project -> Export -> Meta Quest 3 -> Export Project** with debug export enabled.

API references checked against the installed 5.1.0 binaries and matching upstream source:
- https://godotvr.github.io/godot_openxr_vendors/api/class_openxrfbpassthroughextension.html
- https://github.com/GodotVR/godot_openxr_vendors/blob/5.1.0-stable/plugin/src/main/cpp/classes/openxr_meta_passthrough_color_lut.cpp
- The PTE cutout supports Hard, Soft, and Dithered edges.
