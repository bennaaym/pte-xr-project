# Historical live-session scripts

These are the scripts used for the December 5 benchmark, archived for inspection and adaptation. **They are not a ready-to-run benchmark for a newly launched app.** The collector contains process ID `15836` and Godot object IDs from that one app session. Those IDs expire when the app restarts. The restore script also expects that run's specific APK hash, output directory and debugger connection.

To prevent accidental use, Python device scripts exit before invoking ADB unless `PTE_ENABLE_ARCHIVED_DEVICE_SCRIPTS=1`. The GDScript listener has the same guard. Personal paths use `PTE_ROOT`; the restore script reads `PTE_QUEST_SERIAL`. Setting these values alone does not make the archived IDs valid.

## Original setup and protocol

The external workspace layout was `PTE_ROOT/project`, `PTE_ROOT/benchmark-tools`, `PTE_ROOT/benchmark-results`, and `PTE_ROOT/tools/android-sdk/platform-tools/adb`. The helper read `benchmark-tools/command.json` and wrote `benchmark-tools/debug-messages.jsonl`.

The existing APK had Godot remote debugging enabled on device port 6007. A temporary ADB reverse mapping connected that port to the helper's host localhost port 6008. The app was restarted to connect. Before collection, the debugger scene tree and object properties were inspected and fresh object IDs were recorded.

The debugger root was `/root` with scene `res://scenes/Main.tscn`. Live node-path handles were registered relative to the main scene:

| Handle | Path |
| --- | --- |
| 1 | `XRRuntime` |
| 2 | `PassthroughColor` |
| 3 | `RoomLighting` |
| 4 | `XRPlayer/XROrigin3D/HandMeshPassthrough` |

The helper sends Godot Variant packets `[message_name, 1, arguments]`; dictionaries of the form `{"nodepath": "..."}` become `NodePath` values. Handles were registered using `scene:live_node_path`, and object properties were read using `scene:inspect_object`. The saved command file from the original session is intentionally not bundled.

## How the feature states were changed

- **A:** `XRRuntime._disable_mesh_passthrough()` stops depth and color processing, switches to opaque rendering, and hides hand/body masks. The room and XR tracking remain.
- **B:** restart PTE with `_on_session_begun()`, then call `PassthroughColor.end_session()` to reset the filter, release lookup tables and stop its update loop while keeping PTE/depth active.
- **C:** restart the normal PTE session and verify active depth, visible masks, loaded color tables and a nonzero tint.

The Warm room preset was selected through `RoomLighting.apply_preset(1)`. Foveation was set temporarily to level 3 with dynamic foveation off. The sequence was A/B/C/C/B/A, 30 measured seconds each, with transitions, screenshots and state inspection outside the measured windows. The collector's `finally` block attempted to restore Neutral, dynamic foveation and normal PTE/color/depth operation. A separate verification/restart script checked the restoration.

Before adapting these scripts to another session, discover the current device, process and object IDs, establish and verify the debugger bindings, choose new output paths, and inspect the restoration logic for that session. Never replay a previous command file blindly. The original source files and capture data remain in the user's local workspace. No device script was run when preparing this Git branch.
