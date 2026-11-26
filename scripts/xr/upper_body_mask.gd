class_name UpperBodyMask
extends Node3D

const TRACKER_NAME := &"/user/body_tracker"
const BODY_EXTENSION := &"OpenXRFbBodyTrackingExtension"

@onready var torso: MeshInstance3D = $Torso
@onready var left_upper_arm: MeshInstance3D = $LeftUpperArm
@onready var left_forearm: MeshInstance3D = $LeftForearm
@onready var right_upper_arm: MeshInstance3D = $RightUpperArm
@onready var right_forearm: MeshInstance3D = $RightForearm

var status := "Off"


func _ready() -> void:
	set_enabled(false)


func set_enabled(enabled: bool) -> void:
	if enabled == is_processing() and enabled == visible:
		return
	visible = enabled
	set_process(enabled)
	if enabled:
		_update_body()
	else:
		_hide_meshes()
		status = "Off"


func _process(_delta: float) -> void:
	_update_body()


func _update_body() -> void:
	var tracker := XRServer.get_tracker(TRACKER_NAME) as XRBodyTracker
	if not tracker:
		_hide_meshes()
		status = "Waiting for body tracker or permission" if Engine.has_singleton(BODY_EXTENSION) else "Body tracking unavailable"
		return
	if not tracker.has_tracking_data or not (tracker.body_flags & XRBodyTracker.BODY_FLAG_UPPER_BODY_SUPPORTED):
		_hide_meshes()
		status = "Waiting for upper-body pose"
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

	_set_arm(left_upper_arm, left_shoulder, left_elbow, 0.045 * scale_in_world)
	_set_arm(right_upper_arm, right_shoulder, right_elbow, 0.045 * scale_in_world)
	_set_arm(left_forearm, left_elbow, left_wrist, 0.033 * scale_in_world)
	_set_arm(right_forearm, right_elbow, right_wrist, 0.033 * scale_in_world)
	_set_torso(hips, chest, left_shoulder, right_shoulder, scale_in_world)
	var visible_parts := int(torso.visible) + int(left_upper_arm.visible) + int(left_forearm.visible)
	visible_parts += int(right_upper_arm.visible) + int(right_forearm.visible)
	status = "%d/5 body regions" % visible_parts


func _joint_position(tracker: XRBodyTracker, joint: XRBodyTracker.Joint, reference_frame: Transform3D, scale_in_world: float) -> Vector3:
	if not (tracker.get_joint_flags(joint) & XRBodyTracker.JOINT_FLAG_POSITION_VALID):
		return Vector3.INF
	return reference_frame * (tracker.get_joint_transform(joint).origin * scale_in_world)


func _set_arm(part: MeshInstance3D, start: Vector3, end: Vector3, radius: float) -> void:
	var delta := end - start
	part.visible = start.is_finite() and end.is_finite() and delta.length_squared() > 0.000001
	if not part.visible:
		return
	var orientation := Basis(Quaternion(Vector3.UP, delta.normalized()))
	var diameter := 2.0 * radius
	var thickness := Vector3(diameter, (delta.length() + diameter) / 2.0, diameter)
	part.transform = Transform3D(orientation.scaled_local(thickness), start.lerp(end, 0.5))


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
