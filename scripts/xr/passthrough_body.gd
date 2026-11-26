class_name PassthroughBody
extends Node3D
## Shows the passthrough camera image only on proxy meshes for the user's body,
## using Meta passthrough geometry (OpenXRFbPassthroughGeometry, XR_FB_passthrough
## projected layer + XR_FB_triangle_mesh). The virtual room is rendered normally
## everywhere else.
##
## Proxies, all in XROrigin3D space (this node must be a direct child of it):
## - Hands: a capsule per finger bone and a palm box from hand tracking, or a
##   hand-sized box around each controller grip when controllers are held.
## - Arms: upper arm and forearm capsules from two-bone IK between an estimated
##   shoulder and the wrist.
## - Torso: a box below the head, following the head's smoothed yaw.
##
## Each proxy has hole punch enabled: it renders as an opaque mesh that the
## virtual room can occlude and marks where the projected passthrough shows.
## The plugin only creates geometry instances once passthrough has started with
## a projected layer, so callers add the proxies (set_active) before starting
## passthrough.

enum Parts { HANDS, HANDS_AND_ARMS, UPPER_BODY }

const PART_NAMES := {
	Parts.HANDS: "hands",
	Parts.HANDS_AND_ARMS: "hands and arms",
	Parts.UPPER_BODY: "upper body",
}
const GEOMETRY_CLASS := &"OpenXRFbPassthroughGeometry"
const FINGER_CHAINS := [
	[XRHandTracker.HAND_JOINT_THUMB_METACARPAL, XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL,
		XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_THUMB_TIP],
	[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP],
	[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP],
	[XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_RING_FINGER_TIP],
	[XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE,
		XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP],
]

## Proxies are this much larger than the tracked size, so the real edge of the
## body stays inside the passthrough window despite tracking error.
@export var margin := 0.012
@export var upper_arm_length := 0.29
@export var forearm_length := 0.27
@export var upper_arm_radius := 0.06
@export var forearm_radius := 0.05
## Shoulder offsets from the head, in the head's yaw frame (x right, y up, z back).
@export var shoulder_offset := Vector3(0.18, -0.24, 0.06)
@export var torso_size := Vector3(0.40, 0.55, 0.24)
## Controller proxy around the grip pose, in the grip's frame.
@export var controller_hand_size := Vector3(0.10, 0.12, 0.17)
@export var controller_hand_offset := Vector3(0.0, -0.01, 0.03)

var parts := Parts.HANDS_AND_ARMS
var _active := false
var _proxies: Dictionary[String, Node3D] = {}
var _sizes: Dictionary[String, Vector3] = {}
var _torso_yaw := 0.0
var _has_torso_yaw := false

@onready var _camera: XRCamera3D = get_parent().get_node("XRCamera3D")


func _ready() -> void:
	set_process(false)


static func is_supported() -> bool:
	return ClassDB.class_exists(GEOMETRY_CLASS)


func is_active() -> bool:
	return _active


func get_parts_name() -> String:
	return PART_NAMES[parts]


func set_active(enabled: bool) -> void:
	if enabled == _active:
		return
	if enabled and not is_supported():
		push_warning("[Body] %s is unavailable; passthrough body disabled" % GEOMETRY_CLASS)
		return
	_active = enabled
	set_process(enabled)
	_has_torso_yaw = false
	if not enabled:
		for proxy in _proxies.values():
			proxy.queue_free()
		_proxies.clear()
		_sizes.clear()
	else:
		_process(0.0)
	print("[Body] Passthrough body %s (%s)" % ["on" if enabled else "off", get_parts_name()])


func cycle_parts() -> void:
	parts = ((parts + 1) % Parts.size()) as Parts
	print("[Body] Passthrough parts: %s" % get_parts_name())


func _process(delta: float) -> void:
	var head := _camera.transform
	var forward := -head.basis.z
	forward.y = 0.0
	if forward.length_squared() > 0.0001:
		var yaw := atan2(-forward.x, -forward.z)
		_torso_yaw = yaw if not _has_torso_yaw else lerp_angle(_torso_yaw, yaw, clampf(delta * 3.0, 0.0, 1.0))
		_has_torso_yaw = true
	var body_basis := Basis(Vector3.UP, _torso_yaw)

	var used: Dictionary[String, bool] = {}
	for side in ["left", "right"]:
		var wrist = _update_hand(side, used)
		if parts != Parts.HANDS and wrist != null:
			var sign := -1.0 if side == "left" else 1.0
			var shoulder := head.origin + body_basis * Vector3(shoulder_offset.x * sign, shoulder_offset.y, shoulder_offset.z)
			_update_arm(side, shoulder, wrist, body_basis, sign, used)
	if parts == Parts.UPPER_BODY:
		var top := head.origin + body_basis * Vector3(0.0, shoulder_offset.y + 0.06, shoulder_offset.z + 0.04)
		var center := top - Vector3(0.0, torso_size.y * 0.5, 0.0)
		_place_box("torso", Transform3D(body_basis, center), torso_size + Vector3.ONE * margin * 2.0, used)

	for key in _proxies:
		_proxies[key].visible = used.has(key)


## Updates the hand proxies and returns the wrist position, or null if untracked.
func _update_hand(side: String, used: Dictionary[String, bool]):
	var hand := XRServer.get_tracker(StringName("/user/hand_tracker/%s" % side)) as XRHandTracker
	if hand and hand.has_tracking_data and hand.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED:
		var frame := XRServer.get_reference_frame()
		var joint := func(id: int) -> Vector3: return frame * hand.get_hand_joint_transform(id).origin
		for f in FINGER_CHAINS.size():
			var chain: Array = FINGER_CHAINS[f]
			for i in chain.size() - 1:
				var radius := hand.get_hand_joint_radius(chain[i]) + margin
				_place_segment("%s_finger%d_%d" % [side, f, i], joint.call(chain[i]), joint.call(chain[i + 1]), radius, used)
		var palm := frame * hand.get_hand_joint_transform(XRHandTracker.HAND_JOINT_PALM)
		_place_box("%s_palm" % side, palm, Vector3(0.085, 0.03, 0.095) + Vector3.ONE * margin * 2.0, used)
		var wrist: Vector3 = joint.call(XRHandTracker.HAND_JOINT_WRIST)
		_place_segment("%s_wrist" % side, wrist, palm.origin, 0.03 + margin, used)
		return wrist

	var controller := XRServer.get_tracker(StringName("%s_hand" % side)) as XRPositionalTracker
	var grip := controller.get_pose(&"grip") if controller else null
	if grip and grip.has_tracking_data and grip.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_NONE:
		var transform := grip.get_adjusted_transform()
		_place_box("%s_controller_hand" % side, transform.translated_local(controller_hand_offset), controller_hand_size + Vector3.ONE * margin * 2.0, used)
		return transform * Vector3(0.0, -0.01, controller_hand_size.z * 0.5)
	return null


## Two-bone IK: the elbow bends down and outward, away from the body.
func _update_arm(side: String, shoulder: Vector3, wrist: Vector3, body_basis: Basis, sign: float, used: Dictionary[String, bool]) -> void:
	var to_wrist := wrist - shoulder
	var reach := clampf(to_wrist.length(), 0.05, upper_arm_length + forearm_length - 0.001)
	var direction := to_wrist.normalized() if to_wrist.length_squared() > 0.0001 else -body_basis.z
	var along := (upper_arm_length * upper_arm_length - forearm_length * forearm_length + reach * reach) / (2.0 * reach)
	var bend := sqrt(maxf(upper_arm_length * upper_arm_length - along * along, 0.0))
	var pole := body_basis * Vector3(0.6 * sign, -1.0, 0.3)
	pole = (pole - direction * pole.dot(direction))
	pole = pole.normalized() if pole.length_squared() > 0.0001 else body_basis * Vector3(0.0, -1.0, 0.0)
	var elbow := shoulder + direction * along + pole * bend
	_place_segment("%s_upper_arm" % side, shoulder, elbow, upper_arm_radius + margin, used)
	_place_segment("%s_forearm" % side, elbow, wrist, forearm_radius + margin, used)


func _place_segment(key: String, from: Vector3, to: Vector3, radius: float, used: Dictionary[String, bool]) -> void:
	var axis := to - from
	var length := axis.length()
	if length < 0.002:
		return
	var y := axis / length
	var reference := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
	var x := reference.cross(y).normalized()
	var z := x.cross(y)
	var proxy := _proxy(key, Vector3(radius, length, 0.0), func() -> Mesh:
		var capsule := CapsuleMesh.new()
		capsule.radius = radius
		capsule.height = length + radius * 2.0
		capsule.radial_segments = 10
		capsule.rings = 2
		return capsule)
	proxy.transform = Transform3D(Basis(x, y, z), (from + to) * 0.5)
	used[key] = true


func _place_box(key: String, transform: Transform3D, size: Vector3, used: Dictionary[String, bool]) -> void:
	var proxy := _proxy(key, size, func() -> Mesh:
		var box := BoxMesh.new()
		box.size = size
		return box)
	proxy.transform = transform.orthonormalized()
	used[key] = true


## Returns the proxy for key, rebuilding its mesh when its size changed by more
## than 4 mm (finger lengths are only known once hand tracking reports them).
func _proxy(key: String, size: Vector3, make_mesh: Callable) -> Node3D:
	var proxy: Node3D = _proxies.get(key)
	if not proxy:
		proxy = ClassDB.instantiate(GEOMETRY_CLASS)
		proxy.name = key
		proxy.set(&"enable_hole_punch", true)
		add_child(proxy)
		_proxies[key] = proxy
	var change := (_sizes[key] - size).abs() if _sizes.has(key) else Vector3.INF
	if maxf(change.x, maxf(change.y, change.z)) > 0.004:
		_sizes[key] = size
		proxy.set(&"mesh", make_mesh.call())
	return proxy
