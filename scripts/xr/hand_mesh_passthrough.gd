class_name HandMeshPassthrough
extends Node3D

@onready var _hands: Array[XRNode3D] = [$LeftHand, $RightHand]
@onready var upper_body: UpperBodyMask = $UpperBodyMask
var _tracked_mesh_count := 0
var _available_mesh_count := 0


func _ready() -> void:
	set_enabled(false)


func set_enabled(enabled: bool, include_upper_body := false) -> void:
	upper_body.set_enabled(enabled and include_upper_body)
	if visible == enabled and is_processing() == enabled:
		return
	visible = enabled
	set_process(enabled)
	_tracked_mesh_count = 0
	_available_mesh_count = 0
	if enabled:
		_update_hands()
	else:
		for hand in _hands:
			hand.hide()


func _process(_delta: float) -> void:
	_update_hands()


func _update_hands() -> void:
	_tracked_mesh_count = 0
	_available_mesh_count = 0
	for hand in _hands:
		var skeleton := hand.get_node("HandMesh")
		var mesh := skeleton.call("get_mesh_instance") as MeshInstance3D
		if not mesh:
			hand.hide()
			continue
		_available_mesh_count += 1
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tracker := XRServer.get_tracker(hand.tracker) as XRHandTracker
		var tracked := tracker != null and tracker.has_tracking_data and hand.get_has_tracking_data()
		if tracked:
			tracked = tracker.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
			tracked = tracked and bool(tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST) & XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED)
		hand.visible = tracked
		_tracked_mesh_count += int(tracked)


func get_status() -> String:
	if not visible:
		return "Passthrough unavailable"
	if _available_mesh_count == 0:
		return "Hand mesh not available yet"
	if _tracked_mesh_count == 0:
		return "Waiting for bare hands"
	return "%d/2 hands tracked" % _tracked_mesh_count
