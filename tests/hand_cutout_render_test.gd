extends SceneTree
## GPU regression: depth dropouts must not erase tracked fingers; Soft must not stipple.

const PASSTHROUGH_SCENE := preload("res://scenes/xr/HandMeshPassthrough.tscn")
const TOLERANCE := 0.02
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "mobile":
		push_error("Hand cutout regression needs a GPU display and the Mobile renderer.")
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(128, 128)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	viewport.add_child(camera)
	camera.make_current()
	var passthrough := PASSTHROUGH_SCENE.instantiate() as HandMeshPassthrough
	viewport.add_child(passthrough)
	passthrough.set_enabled(true)
	# Use the actual hand material, without requiring an OpenXR hand tracker.
	var hand_material := passthrough.get_node("LeftHand/HandMesh").get("material") as ShaderMaterial
	var sphere := SphereMesh.new()
	sphere.radius = 0.45
	sphere.height = 0.9
	var proxy := MeshInstance3D.new()
	proxy.mesh = sphere
	proxy.material_override = hand_material
	proxy.position.z = -1.5
	viewport.add_child(proxy)
	# A deterministic synthetic depth camera. Foreground=.25, background=.9, invalid=0.
	var depth_projection := Projection.IDENTITY
	depth_projection.z.z = 0.1
	for eye in ["LEFT", "RIGHT"]:
		RenderingServer.global_shader_parameter_set("META_ENVIRONMENT_DEPTH_PROJECTION_VIEW_" + eye, depth_projection)
	RenderingServer.global_shader_parameter_set("META_ENVIRONMENT_DEPTH_TEXEL_SIZE", Vector2.ONE / 16.0)
	RenderingServer.global_shader_parameter_set("META_ENVIRONMENT_DEPTH_AVAILABLE", true)
	var textures: Array[Texture2DArray] = []
	for value in [0.25, 0.9, 0.0]:
		var depth := Image.create(16, 16, false, Image.FORMAT_RF)
		depth.fill(Color(value, 0, 0))
		var texture := Texture2DArray.new()
		texture.create_from_images([depth, depth])
		textures.append(texture)
	for mode: HandMeshPassthrough.CutoutMode in HandMeshPassthrough.CutoutMode.values():
		passthrough.cutout_mode = mode
		passthrough.environment_depth_active = false
		var reference := await _capture(viewport)
		_check(reference.get_pixel(64, 64).a < TOLERANCE, "Hand center must reveal passthrough.")
		passthrough.environment_depth_active = true
		for i in range(textures.size()):
			RenderingServer.global_shader_parameter_set("META_ENVIRONMENT_DEPTH_TEXTURE", textures[i])
			var actual := await _capture(viewport)
			var changed := _changed_alpha_pixels(reference, actual)
			print("[Hand Cutout Test] Mode %d, depth case %d: %d changed hand pixels" % [mode, i, changed])
			_check(changed == 0, "Coarse/missing environment depth erased the tracked hand.")
	# Keep environment-depth trimming for the approximate body capsules.
	proxy.material_override = null
	proxy.mesh = passthrough.upper_body.torso.mesh
	passthrough.cutout_mode = HandMeshPassthrough.CutoutMode.HARD
	RenderingServer.global_shader_parameter_set("META_ENVIRONMENT_DEPTH_TEXTURE", textures[0])
	var body_near := await _capture(viewport)
	RenderingServer.global_shader_parameter_set("META_ENVIRONMENT_DEPTH_TEXTURE", textures[1])
	var body_far := await _capture(viewport)
	_check(body_near.get_pixel(64, 64).a < TOLERANCE and body_far.get_pixel(64, 64).a > 1.0 - TOLERANCE,
		"Body depth trimming must remain active.")
	# Constant coverage across a flat patch: random alpha variation is unwanted in Soft.
	passthrough.environment_depth_active = false
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var arrays := quad.get_mesh_arrays()
	var normals := arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
	normals.fill(Vector3(sqrt(1.0 - 0.06 * 0.06), 0.0, 0.06))
	arrays[Mesh.ARRAY_NORMAL] = normals
	var patch := ArrayMesh.new()
	patch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Keep view directions nearly parallel across the patch so quantized coverage
	# stays within a single alpha band; the normal deliberately tests a soft edge.
	camera.far = 150.0
	proxy.position.z = -100.0
	proxy.mesh = patch
	proxy.material_override = hand_material
	passthrough.cutout_mode = HandMeshPassthrough.CutoutMode.SOFT
	var soft := await _capture(viewport)
	var soft_range := _alpha_range(soft)
	print("[Hand Cutout Test] Uniform Soft patch alpha range: %.3f to %.3f" % [soft_range.x, soft_range.y])
	_check(soft_range.y - soft_range.x < TOLERANCE and soft_range.x > TOLERANCE and soft_range.y < 1.0 - TOLERANCE,
		"Soft coverage must have uniform fractional alpha, without a stipple pattern.")
	passthrough.cutout_mode = HandMeshPassthrough.CutoutMode.DITHERED
	var dithered := await _capture(viewport)
	var dither_range := _alpha_range(dithered)
	_check(dither_range.x < TOLERANCE and dither_range.y > 1.0 - TOLERANCE,
		"The explicit Dithered research condition must still stipple.")
	RenderingServer.global_shader_parameter_set("META_ENVIRONMENT_DEPTH_AVAILABLE", false)
	print("[Hand Cutout Test] %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)


func _capture(viewport: SubViewport) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _changed_alpha_pixels(a: Image, b: Image) -> int:
	var count := 0
	for y in range(a.get_height()):
		for x in range(a.get_width()):
			if absf(a.get_pixel(x, y).a - b.get_pixel(x, y).a) > TOLERANCE:
				count += 1
	return count


func _alpha_range(image: Image) -> Vector2:
	var result := Vector2(1.0, 0.0)
	for y in range(48, 80):
		for x in range(48, 80):
			var alpha := image.get_pixel(x, y).a
			result.x = minf(result.x, alpha)
			result.y = maxf(result.y, alpha)
	return result


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
