# Repository guidance

## Project

This is a Godot 4.7 GDScript project targeting Meta Quest 3 through OpenXR. One Godot world unit equals one meter.

## Architecture

- Keep runtime code in `scripts/` and reusable scenes in `scenes/`.
- `scenes/Main.tscn` is the single application entry point.
- XR-only behavior must be capability-gated and must not break desktop startup.
- Furniture and room components remain separate editable scenes made from primitive meshes until art assets are approved.
- Lighting changes must be handled by `RoomLightingController`; do not mutate room materials for lighting presets.

## XR safety

- Verify vendor-specific APIs against the installed `addons/godotopenxrvendors` version before use.
- Never assume an OpenXR runtime, passthrough, environment depth, or hand tracking is available.
- Do not claim Quest behavior is verified without an on-headset test.
- The passthrough body uses Meta passthrough geometry (`OpenXRFbPassthroughGeometry` proxies built by `PassthroughBody`). Proxies must be in the tree before passthrough starts, so the plugin creates a projected layer. The earlier depth-keying cutout is archived in `archive/pte_depth_cutout/` and is not part of the build.
- Do not implement ML segmentation or color correction until the user asks for them.

## Validation

- Run Godot with `--headless --editor --path . --quit` after changing scenes or scripts.
- Run the desktop smoke test with `--path . --headless --quit-after 120` when practical.

