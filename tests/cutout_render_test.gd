extends SceneTree
## Run with the Mobile renderer and a GPU-backed display driver.

const PASSTHROUGH_SCENE := preload("res://scenes/xr/HandMeshPassthrough.tscn")
const ALPHA_TOLERANCE := 0.02


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "mobile":
		push_error("Cutout render test needs a GPU-backed display driver and the Mobile renderer.")
		quit(1)
		return

	var viewport := SubViewport.new()
	viewport.size = Vector2i(128, 128)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)

	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.make_current()

	var passthrough := PASSTHROUGH_SCENE.instantiate() as HandMeshPassthrough
	viewport.add_child(passthrough)
	# Show the same opaque backdrop before enabling passthrough for the RGB baseline.
	passthrough.show()
	var opaque_room := await _capture(viewport)
	passthrough.cutout_mode = HandMeshPassthrough.CutoutMode.HARD
	passthrough.set_enabled(true)

	var proxy := MeshInstance3D.new()
	proxy.mesh = passthrough.upper_body.torso.mesh
	proxy.position.z = -1.5
	viewport.add_child(proxy)
	var overlap := proxy.duplicate() as MeshInstance3D
	viewport.add_child(overlap)

	var failures := 0
	for mode: HandMeshPassthrough.CutoutMode in HandMeshPassthrough.CutoutMode.values():
		passthrough.cutout_mode = mode
		overlap.hide()
		var single := await _capture(viewport)
		overlap.show()
		var double := await _capture(viewport)
		var partial_pixels := 0
		var has_low_alpha := false
		var has_high_alpha := false
		var max_delta := 0.0
		var max_room_rgb_delta := 0.0
		for y in range(single.get_height()):
			for x in range(single.get_width()):
				var pixel := single.get_pixel(x, y)
				var alpha := pixel.a
				if alpha > ALPHA_TOLERANCE and alpha < 1.0 - ALPHA_TOLERANCE:
					partial_pixels += 1
					has_low_alpha = has_low_alpha or absf(alpha - 1.0 / 3.0) < ALPHA_TOLERANCE
					has_high_alpha = has_high_alpha or absf(alpha - 2.0 / 3.0) < ALPHA_TOLERANCE
				max_delta = maxf(max_delta, absf(alpha - double.get_pixel(x, y).a))
				if alpha == 1.0:
					var room := opaque_room.get_pixel(x, y)
					var rgb_delta := Vector3(pixel.r - room.r, pixel.g - room.g, pixel.b - room.b).abs()
					max_room_rgb_delta = maxf(max_room_rgb_delta, maxf(rgb_delta.x, maxf(rgb_delta.y, rgb_delta.z)))
		var center := single.get_size() / 2
		var has_cutout := single.get_pixelv(center).a < ALPHA_TOLERANCE
		var has_background := single.get_pixel(0, 0).a > 1.0 - ALPHA_TOLERANCE
		var expects_partial := mode == HandMeshPassthrough.CutoutMode.SOFT
		if viewport.use_hdr_2d or max_room_rgb_delta > 0.001:
			failures += 1
			push_error("Cutout mode %d changed the viewport buffer or opaque room color (RGB delta %.4f)." %
				[mode, max_room_rgb_delta])
		var edge_ok := (has_low_alpha and has_high_alpha) if expects_partial else partial_pixels == 0
		if not has_cutout or not has_background or not edge_ok or max_delta > ALPHA_TOLERANCE:
			failures += 1
			push_error("Cutout mode %d: open=%s opaque=%s partial pixels=%d overlap alpha delta=%.3f" %
				[mode, has_cutout, has_background, partial_pixels, max_delta])
		else:
			print("[Cutout Render Test] Mode %d: %d partial pixels, overlap alpha delta %.3f, opaque room RGB delta %.4f" %
				[mode, partial_pixels, max_delta, max_room_rgb_delta])
	quit(0 if failures == 0 else 1)


func _capture(viewport: SubViewport) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()
