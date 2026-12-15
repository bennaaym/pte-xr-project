extends SceneTree

const SCENES := [
	"res://scenes/Main.tscn",
	"res://scenes/players/XRPlayer.tscn",
	"res://scenes/players/DesktopPlayer.tscn",
	"res://scenes/xr/HandMeshPassthrough.tscn",
	"res://scenes/xr/UpperBodyMask.tscn",
	"res://scenes/room/VirtualRoom.tscn",
	"res://scenes/room/components/RoomShell.tscn",
	"res://scenes/room/components/Table.tscn",
	"res://scenes/room/components/CoffeeTable.tscn",
	"res://scenes/room/components/Bookshelf.tscn",
	"res://scenes/room/components/Chair.tscn",
	"res://scenes/room/components/Fireplace.tscn",
	"res://scenes/room/components/Book.tscn",
	"res://scenes/room/components/Whiteboard.tscn",
	"res://scenes/room/components/Door.tscn",
	"res://scenes/room/components/PanelSwitch.tscn",
	"res://scenes/room/components/LightingSwitch.tscn",
	"res://scenes/room/components/CutoutModeSwitch.tscn",
]

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for scene_path in SCENES:
		var packed_scene := load(scene_path) as PackedScene
		_check(packed_scene != null, "Could not load %s" % scene_path)
		if packed_scene:
			var instance := packed_scene.instantiate()
			_check(instance != null, "Could not instantiate %s" % scene_path)
			if instance:
				instance.free()

	var main_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := main_scene.instantiate()
	root.add_child(main)
	await process_frame

	_check(main.get_node_or_null("VirtualRoom") != null, "Main is missing VirtualRoom")
	_check(main.get_node_or_null("XRPlayer") != null, "Main is missing XRPlayer")
	_check(main.get_node_or_null("DesktopPlayer") != null, "Main is missing DesktopPlayer")
	_check(main.get_node_or_null("RoomLighting") != null, "Main is missing RoomLighting")
	_check(main.get_node("XRPlayer").visible == false, "XRPlayer should be disabled in headless fallback")
	_check(main.get_node("DesktopPlayer").visible == true, "DesktopPlayer should be active in headless fallback")
	var xr_runtime := main.get_node("XRRuntime") as XRRuntime
	_check(not root.use_xr, "Desktop fallback should not render through OpenXR")
	_check(not xr_runtime.mesh_passthrough.visible and not xr_runtime.mesh_passthrough.is_processing(),
		"Desktop fallback must keep mesh passthrough disabled")
	_check(not xr_runtime.mesh_passthrough.upper_body.visible and not xr_runtime.mesh_passthrough.upper_body.is_processing(),
		"Desktop fallback must keep upper-body tracking disabled")
	_test_upper_body_mask()
	_test_embodiment(main, xr_runtime)
	_check(main.get_node("VirtualRoom/RoomShell").visible and not root.transparent_bg, "Desktop must retain the opaque room")

	var floor_mesh := main.get_node("VirtualRoom/RoomShell/Floor/Mesh") as MeshInstance3D
	var floor_box := floor_mesh.mesh as BoxMesh
	_check(floor_box.size.is_equal_approx(Vector3(5, 0.1, 5)), "Room floor must be 5 m by 5 m")
	var back_wall_mesh := main.get_node("VirtualRoom/RoomShell/BackWall/Mesh") as MeshInstance3D
	var wall_box := back_wall_mesh.mesh as BoxMesh
	_check(is_equal_approx(wall_box.size.y, 2.9), "Room wall must be 2.9 m high")
	var shell := main.get_node("VirtualRoom/RoomShell")
	for wall_name in ["LeftWall", "RightWall", "BackWall", "FrontWall"]:
		var wall := shell.get_node(wall_name) as StaticBody3D
		var shape := wall.get_node("Collision").shape as BoxShape3D
		var mesh := wall.get_node("Mesh").mesh as BoxMesh
		_check(shape.size.is_equal_approx(mesh.size), wall_name + " collider must match the mesh")
		var offset := Vector2(wall.position.x, wall.position.z).length()
		_check(is_equal_approx(offset - minf(shape.size.x, shape.size.z) / 2.0, 2.5), wall_name + " must be 2.5 m from center")

	var player := main.get_node("DesktopPlayer") as CharacterBody3D
	var grab := player.get_node("GrabSlot") as GrabSlot
	var book := main.get_node("VirtualRoom/TableBook02") as RigidBody3D
	await physics_frame
	await physics_frame
	_test_controller_pickup(main, book)
	var aim := book.global_position
	_check(grab.pick_from_ray(aim + Vector3.UP * 0.35, aim, [player.get_rid()]), "Ray must pick up the upper book")
	_check(book.freeze and grab.held == book, "Picked-up book should be held and frozen")
	var original_height := book.global_position.y
	for step in range(12):
		await physics_frame
		grab.move_held(aim + Vector3.UP * 0.5, 1.0 / 60.0)
	_check(book.global_position.y > original_height + 0.3, "Held book should move with the grab target")
	grab.drop()
	_check(not book.freeze and book.collision_layer == 2, "Dropping must restore physics and collision")
	var dropped_height := book.global_position.y
	for step in range(20):
		await physics_frame
	_check(book.global_position.y < dropped_height - 0.1, "Dropped book should fall under gravity")

	var left_grab := main.get_node("XRPlayer/XROrigin3D/LeftGrab") as GrabSlot
	var right_grab := main.get_node("XRPlayer/XROrigin3D/RightGrab") as GrabSlot
	_check(left_grab.pick_near(book.global_position, 0.06), "A near-hand query should pick up the book")
	_check(not right_grab.try_pick(left_grab.held), "Both hands must not hold the same prop")
	left_grab.drop()

	var start_position := player.global_position
	Input.action_press("move_left")
	for step in range(15):
		await physics_frame
	Input.action_release("move_left")
	_check(player.global_position.x < start_position.x - 0.3, "Desktop movement should change position")

	var board := main.get_node("VirtualRoom/Whiteboard") as Whiteboard
	var marker := board.get_node("Marker") as WhiteboardTool
	var eraser := board.get_node("Eraser") as WhiteboardTool
	var marker_home := marker.transform
	var eraser_home := eraser.transform
	_check(marker.docked and eraser.docked, "Both whiteboard tools should start secured in the tray")
	var center := Whiteboard.CANVAS_SIZE / 2
	var blank := board.canvas.get_pixelv(center)
	var first_point := board.surface.to_global(Vector3(-0.08, 0, 0))
	var second_point := board.surface.to_global(Vector3(0.08, 0, 0))
	for point in [first_point, second_point]:
		var normal := board.global_basis.z
		marker.write_hit(marker.board_hit(point + normal * 0.4, point - normal * 0.02, []))
	_check(board.canvas.get_pixelv(center) != blank, "A writing stroke must fill the gap between samples")
	marker.end_stroke()
	var erase_point := board.surface.global_position
	var board_normal := board.global_basis.z
	_check(grab.try_pick(eraser), "The eraser must work with the shared grab slot")
	var flush_direction := eraser.contact_direction(erase_point + board_normal * 0.03, Vector3.FORWARD, [])
	eraser.aim(flush_direction)
	_check(eraser.global_basis.z.dot(board_normal) > 0.99, "The broad pad should face the board")
	eraser.global_position = erase_point + board_normal * (eraser.tip_offset + 0.005)
	eraser.write_from_tip([])
	_check(board.canvas.get_pixelv(center) == blank, "Touching the board with the eraser must restore the blank surface")
	grab.drop()
	_check(not eraser.docked and not eraser.freeze, "A drop away from the tray should preserve normal gravity")
	marker.write_hit(marker.board_hit(first_point + board_normal * 0.4, first_point - board_normal * 0.02, []))
	marker.write_hit({})
	marker.write_hit(marker.board_hit(second_point + board_normal * 0.4, second_point - board_normal * 0.02, []))
	_check(board.canvas.get_pixelv(center) == blank, "Lifting the marker must break the stroke")

	_check(grab.pick_near(marker.global_position, 0.04), "The marker should be grabbable while docked")
	var resting_marker := marker.global_position
	var move_target := resting_marker + Vector3.UP * 0.06
	grab.move_held(move_target, 1.0 / 60.0)
	_check(marker.global_position.y > resting_marker.y and marker.global_position.y < move_target.y, "The marker should ease toward its target")
	grab.drop(board.tray.global_position + Vector3.UP * 0.1)
	_check(marker.docked and marker.freeze and marker.transform.is_equal_approx(marker_home), "A nearby release should restore the marker tray pose")

	_check(grab.try_pick(eraser), "The eraser should remain selectable after a drop")
	var tray_center := board.tray.global_position
	var placement := eraser.placement_point(tray_center + Vector3.UP * 0.35, tray_center - Vector3.UP * 0.04, [])
	_check(placement.is_finite(), "A desktop aim ray should recognize the tray")
	grab.drop(placement)
	_check(eraser.docked and eraser.freeze and eraser.transform.is_equal_approx(eraser_home), "An aimed drop should restore the eraser tray pose")

	var lighting := main.get_node("RoomLighting") as RoomLightingController
	var panel := main.get_node("VirtualRoom/LightingSwitches")
	var neutral := panel.get_node("Neutral") as LightingSwitch
	var warm := panel.get_node("Warm") as LightingSwitch
	var cool := panel.get_node("Cool") as LightingSwitch
	_check(neutral.indicator.visible and not warm.indicator.visible and not cool.indicator.visible, "Only Neutral should start lit")
	var switch_front := warm.global_position + warm.global_basis.z * 0.8
	_check(grab.press_switch_from_ray(switch_front, warm.global_position, [player.get_rid()]), "The warm switch should respond to an aim ray")
	_check(lighting.preset == RoomLightingController.LightingPreset.WARM, "Warm lighting preset did not apply")
	_check(warm.indicator.visible and not neutral.indicator.visible and not cool.indicator.visible, "Only Warm should be lit after pressing")
	_check(grab.press_switch_near(cool.global_position + cool.global_basis.z * 0.03), "The cool switch should respond to nearby XR input")
	_check(lighting.preset == RoomLightingController.LightingPreset.COOL, "Cool lighting preset did not apply")
	_check(cool.indicator.visible and not neutral.indicator.visible and not warm.indicator.visible, "Only Cool should be lit after pressing")
	cool.press()
	_check(cool.indicator.visible, "Pressing the active switch should leave it on")
	_test_cutout_modes(main, grab, player)

	main.free()
	if _failures.is_empty():
		print("[SmokeTest] PASS - scenes, desktop movement, grab physics, lighting, whiteboard, and cutout modes")
		quit(0)
	else:
		for failure in _failures:
			push_error("[SmokeTest] %s" % failure)
		quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _test_controller_pickup(main: Node, book: RigidBody3D) -> void:
	var player := main.get_node("XRPlayer")
	var origin := player.get_node("XROrigin3D") as XROrigin3D
	# Keep the simulated controller clear of the active desktop player's collider.
	var start := book.global_position + Vector3(-0.4, 0.7, 1.4)
	for side in ["left", "right"]:
		var input := XRControllerTracker.new()
		input.name = side + "_hand"
		XRServer.add_tracker(input)
		var controller := origin.get_node(side.capitalize() + "Controller") as XRController3D
		var slot := origin.get_node(side.capitalize() + "Grab") as GrabSlot
		var pose := Transform3D(Basis.IDENTITY, origin.to_local(start)).looking_at(origin.to_local(book.global_position))
		input.set_pose(&"aim", pose, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		var hand := XRHandTracker.new()
		hand.name = "/test/hand/" + side
		hand.has_tracking_data = true
		hand.hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
		XRServer.add_tracker(hand)
		var action := &"grip" if side == "left" else &"trigger"
		input.set_input(action, 1.0)
		player._update_grab(controller, slot, hand.name, 0.016)
		_check(slot.held == book, side + " controller must pick the aimed book despite optical tracking")
		input.set_input(action, 0.0)
		player._update_grab(controller, slot, hand.name, 0.016)
		_check(slot.held == null and not book.freeze, "Controller release must drop the book")
		XRServer.remove_tracker(hand)
		XRServer.remove_tracker(input)


func _test_cutout_modes(main: Node, grab: GrabSlot, player: CharacterBody3D) -> void:
	var passthrough := main.get_node("XRPlayer/XROrigin3D/HandMeshPassthrough") as HandMeshPassthrough
	var panel := main.get_node("VirtualRoom/CutoutModeSwitches")
	var hard := panel.get_node("Hard") as CutoutModeSwitch
	var soft := panel.get_node("Soft") as CutoutModeSwitch
	var dithered := panel.get_node("Dithered") as CutoutModeSwitch
	_check(passthrough.cutout_mode == HandMeshPassthrough.CutoutMode.SOFT, "Soft cutout edges should be the default")
	_check(soft.indicator.visible and not hard.indicator.visible and not dithered.indicator.visible, "Only Soft should start lit")
	_check(is_zero_approx(passthrough.proxy_inflation), "Cutouts must not extend past the tracked proxies by default")
	var core := passthrough.get_node("RightHand/HandMesh").get("material") as ShaderMaterial
	var rim := core.next_pass as ShaderMaterial
	var lights := main.get_node("VirtualRoom/LightingSwitches") as Node3D
	for pass_material: ShaderMaterial in [core, rim]:
		_check(pass_material.get_shader_parameter(&"panel_clearance") == true, "Both hand passes need panel clearance")
		var to_panel: Transform3D = pass_material.get_shader_parameter(&"world_to_panel")
		for rocker in lights.get_children():
			var local: Vector3 = to_panel * rocker.global_position
			_check(absf(local.x) < 0.31 and absf(local.y) < 0.11 and absf(local.z) < 0.08, "Lighting switch outside hand clearance")
	var tracker := XRHandTracker.new()
	tracker.has_tracking_data = true
	tracker.hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER
	tracker.set_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST, 0)
	_check(not HandMeshPassthrough._has_wrist_pose(tracker), "Reject invalid inferred wrists")
	tracker.set_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID)
	_check(HandMeshPassthrough._has_wrist_pose(tracker), "Accept a valid controller wrist")
	tracker.hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
	tracker.set_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED)
	_check(HandMeshPassthrough._has_wrist_pose(tracker), "Accept a tracked bare wrist")
	tracker.has_tracking_data = false
	_check(not HandMeshPassthrough._has_wrist_pose(tracker), "Hide hands when tracking stops")
	var original_fit := passthrough.hand_inset_mm
	for inset in [0.0, 2.0, original_fit]:
		passthrough.hand_inset_mm = inset
		for material in [core, rim]:
			_check(is_equal_approx(material.get_shader_parameter(&"silhouette_inset"), inset * 0.001), "Hand inset must match on both passes")
	_check(not root.use_hdr_2d, "Soft edges must not raise buffer precision while passthrough is off")
	var switch_front := hard.global_position + hard.global_basis.z * 0.8
	_check(grab.press_switch_from_ray(switch_front, hard.global_position, [player.get_rid()]), "The Hard switch should respond to an aim ray")
	_check(passthrough.cutout_mode == HandMeshPassthrough.CutoutMode.HARD, "Hard cutout mode did not apply")
	_check(hard.indicator.visible and not soft.indicator.visible, "Only Hard should be lit after pressing")
	_check(grab.press_switch_near(dithered.global_position + dithered.global_basis.z * 0.03), "The Dithered switch should respond to nearby XR input")
	_check(passthrough.cutout_mode == HandMeshPassthrough.CutoutMode.DITHERED, "Dithered cutout mode did not apply")
	passthrough.set_enabled(true)
	_check(not root.use_hdr_2d, "Starting passthrough should preserve the original room buffer")
	soft.press()
	_check(not root.use_hdr_2d, "Switching to Soft should preserve the original room buffer")
	hard.press()
	_check(not root.use_hdr_2d, "Switching to Hard should preserve the original room buffer")
	passthrough.set_enabled(false)
	_check(not root.use_hdr_2d, "Disabling passthrough should preserve the original room buffer")


func _test_embodiment(main: Node, runtime: XRRuntime) -> void:
	var right := runtime.xr_origin.get_node("RightController") as XRController3D
	var left := runtime.xr_origin.get_node("LeftController") as XRController3D
	var badge := main.get_node("DesktopStatus/Mode") as Label
	right.button_pressed.emit(&"ax_button")
	_check(runtime.active_mode == XRRuntime.Mode.NON_PTE and runtime.requested_mode == XRRuntime.Mode.PTE, "Ignore A outside XR")
	runtime._session_active = true
	left.button_pressed.emit(&"ax_button")
	right.button_pressed.emit(&"by_button")
	_check(runtime.requested_mode == XRRuntime.Mode.PTE, "Ignore X and B")
	for cycle in 2:
		right.button_pressed.emit(&"ax_button")
		_check(runtime.requested_mode == XRRuntime.Mode.NON_PTE and badge.text == "Non-PTE", "A switches directly to Non-PTE")
		_check(not runtime.mesh_passthrough.visible, "Non-PTE keeps room opaque")
		# Stand in for a started passthrough session on desktop.
		runtime._passthrough = RefCounted.new()
		right.button_pressed.emit(&"ax_button")
		_check(runtime.active_mode == XRRuntime.Mode.PTE and badge.text == "PTE", "A returns directly to PTE")
		runtime._passthrough = null
	runtime._on_session_stopping()


func _test_upper_body_mask() -> void:
	var body := XRBodyTracker.new()
	body.name = UpperBodyMask.TRACKER_NAME
	body.body_flags = XRBodyTracker.BODY_FLAG_UPPER_BODY_SUPPORTED
	body.has_tracking_data = true
	var joints := {
		XRBodyTracker.JOINT_HIPS: Vector3(0.0, 1.0, 0.0),
		XRBodyTracker.JOINT_UPPER_CHEST: Vector3(0.0, 1.45, 0.0),
		XRBodyTracker.JOINT_LEFT_UPPER_ARM: Vector3(-0.2, 1.45, 0.0),
		XRBodyTracker.JOINT_LEFT_LOWER_ARM: Vector3(-0.45, 1.35, 0.0),
		XRBodyTracker.JOINT_LEFT_WRIST: Vector3(-0.65, 1.3, 0.0),
		XRBodyTracker.JOINT_RIGHT_UPPER_ARM: Vector3(0.2, 1.45, 0.0),
	}
	for joint: XRBodyTracker.Joint in joints:
		body.set_joint_flags(joint, XRBodyTracker.JOINT_FLAG_POSITION_VALID)
		body.set_joint_transform(joint, Transform3D(Basis.IDENTITY, joints[joint]))
	XRServer.add_tracker(body)
	var mask := preload("res://scenes/xr/UpperBodyMask.tscn").instantiate() as UpperBodyMask
	root.add_child(mask)
	mask.set_enabled(true)
	_check(mask.torso.visible and mask.left_forearm.visible, "Valid body joints must show the torso and forearm masks")
	_check(not mask.right_forearm.visible, "Missing joint data must hide that arm segment")
	_check(is_equal_approx(mask.left_forearm.basis.x.length(), 0.82), "Slim arm profile must scale width")
	var arrays := mask.left_forearm.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var belly := 0.0
	var cuff := 0.0
	for i in vertices.size():
		var point := vertices[i]
		if is_equal_approx(point.y, 1.0):
			cuff = maxf(cuff, point.x)
		if point.y > 0.1 and point.y < 0.5:
			belly = maxf(belly, point.x)
			_check(normals[i].dot(Vector3(point.x, 0, point.z)) > 0, "Forearm normals must face out")
	_check(belly > cuff and cuff > 0, "Forearm should narrow at the wrist")
	var hand := XRHandTracker.new()
	hand.name = &"/user/hand_tracker/left"
	hand.has_tracking_data = true
	hand.hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
	var wrist := Vector3(-0.66, 1.4, 0.04)
	hand.set_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED)
	hand.set_hand_joint_transform(XRHandTracker.HAND_JOINT_WRIST, Transform3D(Basis.IDENTITY, wrist))
	XRServer.add_tracker(hand)
	mask._process(0.0)
	_check((mask.left_forearm.transform * Vector3.UP).is_equal_approx(wrist), "Forearm must follow the optical wrist")
	XRServer.remove_tracker(hand)
	mask._process(0.0)
	_check((mask.left_forearm.transform * Vector3.UP).is_equal_approx(joints[XRBodyTracker.JOINT_LEFT_WRIST]), "Body wrist fallback failed")
	body.has_tracking_data = false
	mask._process(0.0)
	_check(not mask.torso.visible and not mask.left_forearm.visible, "Lost body tracking must close the mask")
	mask.free()
	XRServer.remove_tracker(body)

