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

## XR mode on Meta Quest 3

1. In Godot, open **Editor → Editor Settings → Export → Android** and set the Java SDK and Android SDK paths.
2. Install the matching templates under **Editor → Manage Export Templates**, then select **Project → Install Android Build Template**. [Godot Gradle setup](https://docs.godotengine.org/en/4.7/tutorials/export/android_gradle_build.html)
3. Enable Developer Mode, connect the Quest by USB, and accept the USB debugging prompt in the headset. Run `adb devices` and check that the headset is listed as `device`. If `adb` is unavailable in your terminal, run it from the Android SDK's `platform-tools` folder. [Meta sideloading guide](https://developers.meta.com/vr/documentation/android-apps/enable-developer-mode/)
4. In **Project → Export**, select **Meta Quest 3**. Keep **Gradle Build**, the **Meta plugin**, and **arm64-v8a** enabled. Use Godot's one-click deploy, or export a debug APK to `builds/pte-xr-quest3.apk` and install it with `adb install -r builds/pte-xr-quest3.apk`.
5. To launch a sideloaded APK, open **Library → Unknown Sources → PTE XR Research** on the headset. [Meta sideloading guide](https://developers.meta.com/vr/documentation/android-apps/enable-developer-mode/)

Use the left thumbstick to walk. Hold the controller grip or pinch to pick up props. Touch the board with a tool to write or erase, and release it near the tray to return it. Aim and pull the trigger or pinch near a wall switch to change the lighting.

Press **A on the right Touch controller** to cycle through normal VR, depth grayscale, binary mask, green overlay, depth cutout, hand mesh passthrough (Mode 5), and upper-body mesh passthrough (Mode 6). In the depth modes, the right thumbstick adjusts maximum distance and depth bias. Press **B** to reset the parameters. In mesh modes, put down the controllers so the Quest can track your bare hands. The panel shows tracking or depth status and FPS. Desktop controls are **M/0–6**, arrows, **F**, **R**, and **P**. See the [PTE-01 implementation and headset checklist](docs/PTE_01_ENVIRONMENT_DEPTH_DEBUGGER.md).

## Progress

- **Implemented:** Furnished room, desktop fallback, XR input, prop pickup and drop, whiteboard, and three exclusive lighting switches. Desktop smoke tests passed. The Quest export preset is configured.
- **Implemented:** Environment depth, configurable depth selection, tracked hand and upper-body mesh masking, and floating XR controls.
- **Left to verify:** Complete the documented Quest 3 stereo, alpha-cutout, performance, and interaction checklist. Headless validation cannot verify headset behavior.
- **Research work remaining:** Hand proxies, RGB segmentation, color correction, and advanced interaction. RGB frame access requires a separate Android Camera2 integration. [XR capability notes](docs/XR_CAPABILITIES.md)
