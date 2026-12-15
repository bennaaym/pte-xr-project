class_name UpperBodyMask
extends Node3D

const TRACKER_NAME := &"/user/body_tracker"
const SIDES := 20
# Distance along the bone (0..1), then the two radii in meters.
# Rounded ends overlap at the elbow and reach slightly inside the palm.
const UPPER := [
	Vector3(-0.15, 0, 0), Vector3(-0.11, 0.036, 0.036),
	Vector3(0, 0.054, 0.054), Vector3(0.16, 0.056, 0.056),
	Vector3(0.34, 0.049, 0.049), Vector3(0.54, 0.048, 0.048),
	Vector3(0.78, 0.041, 0.041), Vector3(0.95, 0.036, 0.036),
	Vector3(1, 0.036, 0.036), Vector3(1.09, 0.025, 0.025), Vector3(1.13, 0, 0),
]
const FOREARM := [
	Vector3(-0.14, 0, 0), Vector3(-0.1, 0.025, 0.025),
	Vector3(0, 0.036, 0.036), Vector3(0.14, 0.043, 0.042),
	Vector3(0.26, 0.045, 0.043), Vector3(0.42, 0.041, 0.038),
	Vector3(0.66, 0.033, 0.029), Vector3(0.88, 0.029, 0.022),
	Vector3(1, 0.031, 0.021), Vector3(1.04, 0.026, 0.018), Vector3(1.08, 0, 0),
]

## Relative to the original arm profile. Adjust for the wearer's build and sleeves.
@export_range(0.6, 1.4, 0.01) var arm_thickness := 0.82

@onready var torso: MeshInstance3D = $Torso
@onready var left_upper_arm: MeshInstance3D = $LeftUpperArm
@onready var left_forearm: MeshInstance3D = $LeftForearm
@onready var right_upper_arm: MeshInstance3D = $RightUpperArm
@onready var right_forearm: MeshInstance3D = $RightForearm

func _ready() -> void:
	left_upper_arm.mesh = _arm_mesh(UPPER)
	right_upper_arm.mesh = left_upper_arm.mesh
	left_forearm.mesh = _arm_mesh(FOREARM)
	right_forearm.mesh = left_forearm.mesh
	set_enabled(false)


func _arm_mesh(profile: Array) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in profile.size():
		var section: Vector3 = profile[ring]
		for side in SIDES:
			var angle := TAU * side / SIDES
			surface.add_vertex(Vector3(section.y * cos(angle), section.x, section.z * sin(angle)))
			if ring == 0:
				continue
			var a := (ring - 1) * SIDES + side
			var b := (ring - 1) * SIDES + (side + 1) % SIDES
			if ring > 1:
				surface.add_index(a)
				surface.add_index(b)
				surface.add_index(a + SIDES)
			if ring < profile.size() - 1:
				surface.add_index(b)
				surface.add_index(b + SIDES)
				surface.add_index(a + SIDES)
	surface.generate_normals()
	return surface.commit()


func set_enabled(enabled: bool) -> void:
	if enabled == is_processing() and enabled == visible:
		return
	visible = enabled
	set_process(enabled)
	if enabled:
		_update_body()
	else:
		_hide_meshes()


func _process(_delta: float) -> void:
	_update_body()


func _update_body() -> void:
	var tracker := XRServer.get_tracker(TRACKER_NAME) as XRBodyTracker
	if not tracker or not tracker.has_tracking_data or not (tracker.body_flags & XRBodyTracker.BODY_FLAG_UPPER_BODY_SUPPORTED):
		_hide_meshes()
		return

	# The vendor joint positions are in OpenXR play space. This mask is under
	# XROrigin3D, so apply Godot's reference frame once in local coordinates.
	var reference_frame := XRServer.get_reference_frame()
	var scale_in_world := XRServer.world_scale
	var left_shoulder := _joint_position(tracker, XRBodyTracker.JOINT_LEFT_UPPER_ARM, reference_frame, scale_in_world)
	var left_elbow := _joint_position(tracker, XRBodyTracker.JOINT_LEFT_LOWER_ARM, reference_frame, scale_in_world)
	var left_wrist := _joint_position(tracker, XRBodyTracker.JOINT_LEFT_WRIST, reference_frame, scale_in_world)
	var right_shoulder := _joint_position(tracker, XRBodyTracker.JOINT_RIGHT_UPPER_ARM, reference_frame, scale_in_world)
	var right_elbow := _joint_position(tracker, XRBodyTracker.JOINT_RIGHT_LOWER_ARM, reference_frame, scale_in_world)
	var right_wrist := _joint_position(tracker, XRBodyTracker.JOINT_RIGHT_WRIST, reference_frame, scale_in_world)
	var hips := _joint_position(tracker, XRBodyTracker.JOINT_HIPS, reference_frame, scale_in_world)
	var chest := _joint_position(tracker, XRBodyTracker.JOINT_UPPER_CHEST, reference_frame, scale_in_world)

	_set_arm(left_upper_arm, left_shoulder, left_elbow)
	_set_arm(right_upper_arm, right_shoulder, right_elbow)
	_set_forearm(left_forearm, left_elbow, left_wrist, &"/user/hand_tracker/left", reference_frame)
	_set_forearm(right_forearm, right_elbow, right_wrist, &"/user/hand_tracker/right", reference_frame)
	_set_torso(hips, chest, left_shoulder, right_shoulder, scale_in_world)


func _joint_position(tracker: XRBodyTracker, joint: XRBodyTracker.Joint, reference_frame: Transform3D, scale_in_world: float) -> Vector3:
	if not (tracker.get_joint_flags(joint) & XRBodyTracker.JOINT_FLAG_POSITION_VALID):
		return Vector3.INF
	return reference_frame * (tracker.get_joint_transform(joint).origin * scale_in_world)


func _set_forearm(part: MeshInstance3D, elbow: Vector3, wrist: Vector3, path: StringName, frame: Transform3D) -> void:
	var hand := XRServer.get_tracker(path) as XRHandTracker
	var across := Vector3.ZERO
	if hand and hand.has_tracking_data and hand.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED:
		var tracked := XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
		var joint := XRHandTracker.HAND_JOINT_WRIST
		if hand.get_hand_joint_flags(joint) & tracked:
			wrist = frame * (hand.get_hand_joint_transform(joint).origin * XRServer.world_scale)
			var index := XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL
			var pinky := XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL
			if hand.get_hand_joint_flags(index) & hand.get_hand_joint_flags(pinky) & tracked:
				across = frame.basis * (hand.get_hand_joint_transform(index).origin - hand.get_hand_joint_transform(pinky).origin)
	_set_arm(part, elbow, wrist, across)


func _set_arm(part: MeshInstance3D, start: Vector3, end: Vector3, across := Vector3.ZERO) -> void:
	var delta := end - start
	part.visible = start.is_finite() and end.is_finite() and delta.length_squared() > 0.000001
	if not part.visible:
		return
	var axis := delta.normalized()
	var width := across.slide(axis)
	var orientation := Basis(Quaternion(Vector3.UP, axis))
	if width.length_squared() > 0.0001:
		width = width.normalized()
		orientation = Basis(width, axis, width.cross(axis))
	var thickness := XRServer.world_scale * arm_thickness
	part.transform = Transform3D(orientation.scaled_local(Vector3(thickness, delta.length(), thickness)), start)


func _set_torso(hips: Vector3, chest: Vector3, left_shoulder: Vector3, right_shoulder: Vector3, scale_in_world: float) -> void:
	torso.hide()
	if not (hips.is_finite() and chest.is_finite() and left_shoulder.is_finite() and right_shoulder.is_finite()):
		return
	var spine := chest - hips
	var shoulders := right_shoulder - left_shoulder
	var across := shoulders.slide(spine.normalized())
	if spine.length_squared() < 0.000001 or across.length_squared() < 0.000001:
		return
	var up := spine.normalized()
	var right := across.normalized()
	var frame := Basis(right, up, right.cross(up))
	var width := clampf(across.length() * 0.95, 0.26 * scale_in_world, 0.48 * scale_in_world)
	var dimensions := Vector3(width, spine.length() * 1.2, 0.18 * scale_in_world)
	torso.transform = Transform3D(frame.scaled_local(dimensions), hips.lerp(chest, 0.55))
	torso.show()


func _hide_meshes() -> void:
	torso.hide()
	left_upper_arm.hide()
	left_forearm.hide()
	right_upper_arm.hide()
	right_forearm.hide()
