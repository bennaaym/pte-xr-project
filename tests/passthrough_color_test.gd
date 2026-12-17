extends SceneTree

class FakeLut extends RefCounted:
	var image: Image
	func _init(value: Image) -> void:
		image = value

class TestColor extends PassthroughColorController:
	var created := 0
	var fail_creation := false
	var hand_points: Dictionary[StringName, PackedVector3Array] = {}
	func _create_lut(image: Image) -> RefCounted:
		created += 1
		return null if fail_creation else FakeLut.new(image)
	func _tracked_hand_points(tracker_name: StringName) -> PackedVector3Array:
		return hand_points.get(tracker_name, PackedVector3Array())

class FakePassthrough extends RefCounted:
	var started := true
	var color_capable := true
	var maximum := 16
	var mode := 0
	var weight := 0.0
	var target: RefCounted
	var calls := 0
	func is_passthrough_started() -> bool: return started
	func has_color_passthrough_capability() -> bool: return color_capable
	func get_max_color_lut_resolution() -> int: return maximum
	func set_passthrough_filter(value: int) -> void:
		mode = value
		calls += 1
	func set_color_lut(value: float, lut: RefCounted) -> void:
		mode = 4
		weight = value
		target = lut
		calls += 1

var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)

func run() -> void:
	var main: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var lights: RoomLightingController = main.get_node("RoomLighting")
	var installed: PassthroughColorController = main.get_node("PassthroughColor")
	var runtime: XRRuntime = main.get_node("XRRuntime")
	check(runtime.passthrough_color == installed, "XR runtime must use the installed controller")
	check(not installed.is_processing() and installed._extension == null, "Desktop never creates native color LUTs")
	var shader_before: Material = runtime.mesh_passthrough.get_node("LeftHand/HandMesh").get("material")
	lights.apply_preset(RoomLightingController.LightingPreset.COOL)
	check(installed._target_tint < 0.0, "Existing room signal selects blue passthrough tint")
	check(not root.transparent_bg and not runtime.mesh_passthrough.visible, "Color changes must not expose passthrough on desktop")
	check(runtime.mesh_passthrough.get_node("LeftHand/HandMesh").get("material") == shader_before, "Cutout material stays untouched")

	var controller := TestColor.new()
	main.add_child(controller)
	var extension := FakePassthrough.new()
	lights.apply_preset(RoomLightingController.LightingPreset.NEUTRAL)
	check(not controller.begin_session(null), "Missing extension is safe")
	var missing := RefCounted.new()
	check(not controller.begin_session(missing), "Missing extension API is safe")
	extension.started = false
	check(not controller.begin_session(extension), "No native allocation before passthrough starts")
	extension.started = true
	extension.maximum = 0
	check(not controller.begin_session(extension), "Absent LUT support keeps original passthrough")
	extension.maximum = 16
	extension.color_capable = false
	check(not controller.begin_session(extension), "Monochrome runtimes are left untouched")
	extension.color_capable = true
	check(controller.begin_session(extension), "Supported session enables color matching")
	controller._process(0.1)
	check(extension.mode == 0, "Neutral without a local lighting sample keeps original camera colors")
	check(controller.created == 2, "Only two native tables are allocated per session")

	var identity := controller.make_lut_image(Color.WHITE)
	check(identity.get_size() == Vector2i(256, 16) and identity.get_format() == Image.FORMAT_RGB8, "LUT layout matches installed vendor API")
	check(identity.get_pixel(15, 0) == Color.RED, "Red varies across a LUT slice")
	check(identity.get_pixel(0, 15) == Color.GREEN, "Green varies down each slice")
	check(identity.get_pixel(240, 0) == Color.BLUE, "Blue identifies a LUT slice")
	check(identity.get_pixel(255, 15) == Color.WHITE, "Identity mapping preserves white")

	lights.apply_preset(RoomLightingController.LightingPreset.WARM)
	controller._process(0.08)
	check(extension.mode == 4 and extension.weight > 0.0 and extension.weight < controller.tint_strength,
		"Warm tint approaches its target gradually")
	var halfway := controller._visible_tint
	lights.apply_preset(RoomLightingController.LightingPreset.COOL)
	check(is_equal_approx(controller._visible_tint, halfway), "Rapid switching does not reset visible tint")
	controller._process(1.0)
	check(extension.mode == 4 and controller._visible_tint < 0.0, "Cool switches to the blue table")
	var cool_image := (extension.target as FakeLut).image
	var cool := cool_image.get_pixel(136, 8)
	check(cool.b > cool.g and cool.g > cool.r, "Cool retains color detail with a blue bias")
	check(cool_image.get_pixel(0, 0) == Color.BLACK, "Tint does not add a flat colored haze to blacks")
	check(cool_image.get_pixel(255, 15) == Color.WHITE, "Tint preserves white highlights")
	var shadow := cool_image.get_pixel(17, 1)
	var highlight := cool_image.get_pixel(238, 14)
	check((shadow.b - shadow.r) / shadow.b < (cool.b - cool.r) / cool.b, "Shadows receive less relative tint than midtones")
	check((highlight.b - highlight.r) / highlight.b < (cool.b - cool.r) / cool.b, "Highlights receive less relative tint than midtones")
	var calls := extension.calls
	controller._process(1.0)
	check(controller.created == 2 and extension.calls == calls, "Stable color causes no native style updates or allocation")
	lights.apply_preset(RoomLightingController.LightingPreset.WARM)
	controller._process(1.0)
	var warm := (extension.target as FakeLut).image.get_pixel(136, 8)
	check(warm.r > warm.g and warm.g > warm.b, "Warm has an amber bias")
	controller.enabled = false
	controller._process(1.0)
	check(extension.mode == 0, "Turning matching off restores natural colors")
	controller.enabled = true
	controller._process(1.0)
	check(extension.mode == 4, "Turning matching back on restores current room preset")
	lights.apply_preset(RoomLightingController.LightingPreset.NEUTRAL)
	controller._process(1.0)
	check(extension.mode == 0, "Neutral removes the filter completely")
	lights.apply_preset(RoomLightingController.LightingPreset.COOL)
	controller.end_session()
	check(extension.mode == 0 and controller._warm_lut == null and controller._cool_lut == null and not controller.is_processing(),
		"Session stop clears filters and releases tables")
	extension.maximum = 8
	check(controller.begin_session(extension), "A session can restart after cleanup")
	controller._process(1.0)
	check(extension.mode == 4, "Session restart reapplies the already-selected preset")
	check((extension.target as FakeLut).image.get_size() == Vector2i(64, 8), "Session honors the headset's LUT size limit")
	controller.transition_seconds = 0.0
	lights.apply_preset(RoomLightingController.LightingPreset.WARM)
	controller._process(0.1)
	check(extension.mode == 4 and controller._visible_tint == controller._target_tint,
		"Zero-duration mode reaches the target on the next style update")
	controller.transition_seconds = 0.35
	lights.apply_preset(RoomLightingController.LightingPreset.COOL)
	extension.started = false
	calls = extension.calls
	controller._process(0.1)
	check(extension.calls == calls, "Paused passthrough receives no compositor calls")
	extension.started = true
	controller._process(1.0)
	check(extension.calls > calls and controller._visible_tint < 0.0, "Resumed passthrough gets the current tint")

	# Test the real room sampler and adaptation without a hardware tracker.
	controller.transition_seconds = 0.0
	var origin := XROrigin3D.new()
	var camera := XRCamera3D.new()
	main.add_child(origin)
	origin.add_child(camera)
	camera.position = Vector3(0, 1.3, 1.75)
	var center := Vector3(0, 1.30, 1.25)
	var fire := lights.fireplace_light.global_position + Vector3(0, 0.58, 0.36)
	var lamp: Vector3 = lights.get_node("ReadingLampLight").global_position + Vector3(0, -0.22, 0.35)
	var left := PassthroughColorController.HAND_TRACKERS[0] as StringName
	var right := PassthroughColorController.HAND_TRACKERS[1] as StringName
	lights.apply_preset(RoomLightingController.LightingPreset.NEUTRAL)
	controller.hand_points[left] = PackedVector3Array([center])
	check(controller.begin_session(extension, origin, camera), "Adaptive session starts with a camera and tracking origin")
	controller._process(0.1)
	var center_tint := controller._visible_tint
	check(absf(center_tint) < 0.04, "Default lighting stays nearly natural away from local warm lights")
	var cached_count := controller.created
	controller.hand_points[left] = PackedVector3Array([fire])
	controller._process(0.1)
	var fire_tint := controller._visible_tint
	check(fire_tint > center_tint + 0.1, "The fireplace warms a tracked hand without a switch press")
	controller.hand_points[left] = PackedVector3Array([lamp])
	controller._process(0.1)
	check(controller._visible_tint > center_tint + 0.08, "The reading lamp also warms the tint")
	controller.hand_points[left] = PackedVector3Array([fire, center])
	controller._process(0.1)
	var mixed_joints := controller._visible_tint
	check(mixed_joints < fire_tint, "A second visible joint contributes to the light estimate")
	controller.hand_points[left] = PackedVector3Array([fire, fire])
	controller.hand_points[right] = PackedVector3Array([center])
	controller._process(0.1)
	var mixed_hands := controller._visible_tint
	check(mixed_hands < lerpf(center_tint, fire_tint, 0.5), "The nearer hand has more influence")
	controller.hand_points[left] = PackedVector3Array([fire])
	controller._process(0.1)
	check(is_equal_approx(controller._visible_tint, mixed_hands), "Extra tracked joints alone do not add hand weight")
	controller.hand_points[right] = PackedVector3Array([Vector3(10, 1.3, 1.25)])
	controller._process(0.1)
	check(is_equal_approx(controller._visible_tint, fire_tint), "An off-screen hand does not bias the sample")
	controller.hand_points[right] = PackedVector3Array([Vector3(0, 1.3, 3.0)])
	controller._process(0.1)
	check(is_equal_approx(controller._visible_tint, fire_tint), "A hand behind the camera does not bias the sample")
	lights.apply_preset(RoomLightingController.LightingPreset.COOL)
	controller._process(0.1)
	var cool_fire := controller._visible_tint
	controller.preset_tint_floor = 1.0
	controller._process(0.1)
	check(is_equal_approx(controller._visible_tint, -controller.tint_strength), "The configurable floor applies before tint strength")
	controller.preset_tint_floor = 0.0
	controller._process(0.1)
	check(controller._visible_tint > -controller.tint_strength, "Lowering the floor lets local light soften the preset")
	controller.preset_tint_floor = 0.10
	controller.hand_points[left] = PackedVector3Array([center])
	controller._process(0.1)
	check(controller._visible_tint < cool_fire and cool_fire < 0.0, "Cool remains blue but warmer sources temper it")
	lights.apply_preset(RoomLightingController.LightingPreset.WARM)
	controller._process(0.1)
	var warm_center := controller._visible_tint
	controller.hand_points[left] = PackedVector3Array([fire])
	controller._process(0.1)
	check(controller._visible_tint > warm_center and warm_center > 0.0, "Warm remains amber and intensifies near the fireplace")
	controller.hand_points.clear()
	lights.apply_preset(RoomLightingController.LightingPreset.NEUTRAL)
	camera.position = fire + Vector3(0, 0.25, 0.35)
	controller._process(0.1)
	check(controller._visible_tint > center_tint + 0.1, "Tracking loss samples room light in front of the headset")
	lights.fireplace_light.hide()
	controller._process(0.1)
	check(controller._visible_tint < fire_tint, "Hidden lights stop contributing without a preset change")
	lights.fireplace_light.show()
	check(controller.created == cached_count, "Movement and light changes reuse the session's two tables")
	extension.started = true
	controller.fail_creation = true
	check(not controller.begin_session(extension), "Allocation failure is reported to the caller")
	check(controller._extension == null and extension.mode == 0, "Failed LUT creation returns to natural passthrough")
	controller.free()
	main.free()
	print("[PTE Color Test] ", checks, " checks, ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)
