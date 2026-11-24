# Pass-Through Embodiment - Godot XR scaffold

This Godot project supports Pass-Through Embodiment (PTE) research on Meta Quest 3. The furnished room runs on desktop and in OpenXR, with three lighting presets and movable books and a mug.

## Toolchain

- Godot 4.7.2 stable
- GDScript
- OpenXR built into Godot
- Godot OpenXR Vendors 5.1.0-stable in `addons/godotopenxrvendors`
- OpenJDK 17 and Android SDK API 35/36 for Quest exports
- Mobile renderer with ETC2/ASTC texture import enabled

The vendor plugin version is pinned to the newest stable release verified to support Godot 4.6 and later. Do not replace it with a prerelease without retesting the project and Quest export.

## Running

Open this folder in Godot and run `scenes/Main.tscn` (it is configured as the main scene). With a usable OpenXR runtime, the application initializes the XR player. Otherwise it activates the desktop player.

Desktop controls:

- `W`, `A`, `S`, `D`: move
- Mouse: look
- `Shift`: sprint
- `Esc`: release/capture the mouse
- Aim the crosshair at a book or the mug, then press `E` or left-click to pick it up. Press again to drop it.

The three switches beside the door opposite the fireplace select Neutral, Warm, or Cool lighting. Aim and press `E` or click on desktop. On Quest, aim and pull the controller trigger, or pinch close to a switch with hand tracking. The illuminated switch shows the active preset.

On Quest, use the left thumbstick to walk. Hold either controller's grip near a movable object or while pointing at it, then release the grip to drop it. With optical hand tracking active, pinch near the object and open your fingers to release it. The table stacks, mantel book, side-table book and mug, and two shelf books are movable. The rest of the bookshelf is scenery.

The whiteboard is on the right wall. On desktop, aim at a tool in its tray and press `E` or click to pick it up. Aim at the board and hold left-click while moving the mouse to write or erase. Release left-click to lift the tool. Aim at the tray and press `E` to return the tool. In XR, grab or pinch a tool and bring it to the board. Lift it to break the stroke and release it near the tray to return it. The board starts blank each run.

## Scene structure

- `scenes/Main.tscn`: runtime selection, furnished room, world environment, lighting
- `scenes/players/XRPlayer.tscn`: OpenXR origin, camera, hand trackers, environment-depth node
- `scenes/players/DesktopPlayer.tscn`: keyboard/mouse fallback
- `scenes/room/VirtualRoom.tscn`: editable room composition
- `scenes/room/components/`: reusable shell and furniture scenes
- `scripts/xr/`: OpenXR lifecycle and capability reporting
- `scripts/lighting/`: lighting presets and public lighting API

The room has a 6.4 m × 6.8 m interior and a 2.9 m ceiling. The furnishings use real-world proportions.

## XR preparation and limitations

The room starts in immersive VR. To test passthrough and depth, enable the corresponding options on the `XRRuntime` node in `Main.tscn`. The runtime checks support before enabling alpha blending and waits for an active OpenXR session before starting environment depth.

Raw RGB camera frames are not exposed by OpenXR passthrough. Meta's current Quest camera access is an Android Camera2 API requiring Horizon OS support, runtime camera permission, and native Android integration. OpenXR Vendors 5.1.0 provides compositor passthrough, depth, and passthrough color filters, but no GDScript RGB-frame API. See `docs/XR_CAPABILITIES.md` before starting color analysis.

## Quest 3 manual test

1. Put the Quest 3 in Developer Mode and connect it by USB.
2. Accept the headset's USB debugging prompt.
3. In Godot Editor Settings, set Android SDK Path to `C:/Users/bennaaym/AppData/Local/Android/Sdk` and Java SDK Path to `C:/Program Files/Microsoft/jdk-17.0.16.8-hotspot`.
4. Download `Godot_v4.7.2-stable_export_templates.tpz` from the official Godot 4.7.2 release (1.19 GB). In Godot, use Editor > Manage Export Templates > Install from File and select it.
5. Use Project > Install Android Build Template. The generated `android/` directory is intentionally ignored by Git.
6. Open Project > Export > Meta Quest 3, verify the Meta plugin and `arm64-v8a` settings, then use one-click deploy.
7. On first launch, grant any requested spatial/environment permissions.
8. Verify stereo rendering, head pose and floor height. Walk with the thumbstick, hold and release a book with each grip, then repeat the pickup with a pinch in optical hand-tracking mode.
9. For the separate capability check, enable passthrough and environment depth on `XRRuntime`, re-export, and verify supported-mode logging and occlusion.

Headset functionality remains unverified until these steps are completed on physical hardware.

## Validation

Run the repository smoke test with:

```powershell
Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . --script res://tests/smoke_test.gd
```

The test loads the modular scenes, exercises desktop fallback and movement, checks room dimensions and lighting presets, and verifies pickup, carry, and drop physics.

