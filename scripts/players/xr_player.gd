extends Node3D

const THUMB_TIP := XRHandTracker.HAND_JOINT_THUMB_TIP
const INDEX_TIP := XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP

@export var walk_speed := 1.35
@onready var origin: XROrigin3D = $XROrigin3D
@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left: XRController3D = $XROrigin3D/LeftController
@onready var right: XRController3D = $XROrigin3D/RightController
@onready var body: CharacterBody3D = $WalkingBody
var _trigger_down: Dictionary[GrabSlot, bool] = {}
var _pinch_down: Dictionary[GrabSlot, bool] = {}


func _physics_process(delta: float) -> void:
	var stick := left.get_vector2(&"primary") if left.get_has_tracking_data() else Vector2.ZERO
	if stick.length() > 0.2:
		var forward := -camera.global_basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var direction := (forward.cross(Vector3.UP) * stick.x + forward * stick.y).limit_length()
		body.global_position = Vector3(camera.global_position.x, origin.global_position.y, camera.global_position.z)
		var before := body.global_position
		body.velocity = direction * walk_speed
		body.move_and_slide()
		var traveled := body.global_position - before
		origin.global_position += Vector3(traveled.x, 0, traveled.z)
	else:
		body.global_position = Vector3(camera.global_position.x, origin.global_position.y, camera.global_position.z)

	_update_grab(left, $XROrigin3D/LeftGrab, &"/user/hand_tracker/left", delta)
	_update_grab(right, $XROrigin3D/RightGrab, &"/user/hand_tracker/right", delta)


func _update_grab(controller: XRController3D, slot: GrabSlot, tracker_name: StringName, delta: float) -> void:
	var tracker := XRServer.get_tracker(tracker_name) as XRHandTracker
	if tracker and tracker.has_tracking_data and tracker.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED:
		_trigger_down[slot] = false
		_update_pinch(tracker, slot, delta)
		return

	_pinch_down[slot] = false
	var tracked := controller.get_has_tracking_data()
	var grip := controller.get_float(&"grip") if tracked else 0.0
	var hand := controller.global_position
	var forward := -controller.global_basis.z
	var trigger := tracked and controller.get_float(&"trigger") > 0.65
	var trigger_pressed: bool = trigger and not _trigger_down.get(slot, false)
	_trigger_down[slot] = trigger
	if trigger_pressed and not is_instance_valid(slot.held):
		if slot.press_switch_from_ray(hand, hand + forward * 1.3, [body.get_rid()]):
			return
	_show_pointer(slot, tracked, hand + forward * 0.22)
	if is_instance_valid(slot.held):
		if grip < 0.35:
			slot.drop(hand + forward * 0.22 if tracked else Vector3.INF)
		else:
			_move_held(slot, hand + forward * 0.22, forward, delta)
	elif grip > 0.65:
		if not slot.pick_near(hand, 0.16):
			slot.pick_from_ray(hand, hand + forward * 1.15, [body.get_rid()])


func _update_pinch(tracker: XRHandTracker, slot: GrabSlot, delta: float) -> void:
	var tracked_flag := XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
	if not (tracker.get_hand_joint_flags(THUMB_TIP) & tracker.get_hand_joint_flags(INDEX_TIP) & tracked_flag):
		_pinch_down[slot] = false
		_show_pointer(slot, false, Vector3.ZERO)
		slot.drop()
		return

	var thumb := tracker.get_hand_joint_transform(THUMB_TIP).origin
	var index := tracker.get_hand_joint_transform(INDEX_TIP).origin
	var pinch_distance := thumb.distance_to(index)
	var pinch_center := origin.to_global(XRServer.get_reference_frame() * thumb.lerp(index, 0.5))
	var was_pinched: bool = _pinch_down.get(slot, false)
	_pinch_down[slot] = pinch_distance < (0.043 if was_pinched else 0.027)
	_show_pointer(slot, true, pinch_center)
	if is_instance_valid(slot.held):
		if pinch_distance > 0.043:
			slot.drop(pinch_center)
		else:
			var distal := tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL).origin
			var direction := (origin.global_basis * XRServer.get_reference_frame().basis * (index - distal)).normalized()
			_move_held(slot, pinch_center, direction, delta)
	elif pinch_distance < 0.027:
		if not was_pinched and slot.press_switch_near(pinch_center):
			return
		slot.pick_near(pinch_center, 0.095)


func _move_held(slot: GrabSlot, target: Vector3, direction: Vector3, delta: float) -> void:
	var tool := slot.held as WhiteboardTool
	var excluded: Array[RID] = [body.get_rid()]
	if tool:
		tool.aim(tool.contact_direction(target, direction, excluded), delta)
	slot.move_held(target, delta)
	if tool:
		tool.write_from_tip(excluded)


func _show_pointer(slot: GrabSlot, tracked: bool, point: Vector3) -> void:
	var pointer := slot.get_node("Pointer") as MeshInstance3D
	pointer.visible = tracked and not is_instance_valid(slot.held)
	if pointer.visible:
		pointer.global_position = point
