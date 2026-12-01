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

Use the left thumbstick to walk. Hold the controller grip or pinch to pick up props. Touch the board with a tool to write or erase, and release it near the tray to return it. Aim and pull the trigger or pinch near a wall switch to change the lighting.

Upper-body mesh passthrough starts automatically on supported headsets. Grant body tracking permission if prompted and put down the controllers for bare-hand tracking. Live passthrough appears inside the tracked hand, arm, and torso masks, and the rest of the room stays virtual.

Press **Hard**, **Soft**, or **Dithered** on the *Cutout edge* panel to change how the boundary between your body and the room is drawn. These are the three PTE edge treatments from Waldow et al.: a sharp binary edge, a smooth alpha gradient, and a high-frequency stipple. Soft is the default. When the headset grants the scene (spatial data) permission, the Quest depth sensor trims each tracked mask to your real silhouette. Otherwise, the tracked meshes alone define the cutout.

## Progress

- The furnished room supports desktop and XR input, prop pickup and drop, a whiteboard, and three lighting presets.
- Upper-body mesh passthrough uses the Quest compositor, skinned hand meshes, and body-tracked arm and torso geometry. [XR capability notes](docs/XR_CAPABILITIES.md)
- The PTE cutout supports Hard, Soft, and Dithered edges, with optional Meta environment-depth refinement. These are validated on desktop only. They still need an on-headset test.
