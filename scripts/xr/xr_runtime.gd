class_name XRRuntime
extends Node

signal xr_mode_changed(enabled: bool)

const POSE_LOG_INTERVAL_MS := 1000
const PASSTHROUGH_START_TIMEOUT_MS := 1500

@export var xr_player_path: NodePath
@export var desktop_player_path: NodePath
@export var world_environment_path: NodePath
@export var allow_passthrough := true
@export var passthrough_hidden_paths: Array[NodePath] = []
@export var request_environment_depth := true

@onready var xr_player: Node3D = get_node(xr_player_path)
@onready var xr_origin: XROrigin3D = xr_player.get_node("XROrigin3D")
@onready var xr_camera: XRCamera3D = xr_origin.get_node("XRCamera3D")
@onready var desktop_player: CharacterBody3D = get_node(desktop_player_path)
@onready var world_environment: WorldEnvironment = get_node(world_environment_path)

var openxr_interface: XRInterface
var _depth_extension: Object
var _xr_active := false
var _spawn_aligned := false
var _xr_started_at_ms: int
var _next_pose_log_ms: int
var _passthrough_enabled := false
var _environment_depth_debug_active := false
var _passthrough_start_deadline_ms := 0
var _passthrough_hidden: Array[Node3D] = []
var _vr_background_mode: Environment.BGMode
var _vr_background_color: Color
var _vr_transparent_bg: bool


func _ready() -> void:
	set_process(false)
	openxr_interface = XRServer.find_interface("OpenXR")
	if DisplayServer.get_name() == "headless":
		print("[XR] Headless display detected; using desktop fallback")
		_activate_desktop()
		return

	if openxr_interface == null:
		push_warning("[XR] OpenXR interface is unavailable; using desktop fallback")
		_activate_desktop()
		return

	if not openxr_interface.initialize():
		push_warning("[XR] OpenXR runtime did not initialize; using desktop fallback")
		_activate_desktop()
		return

	_xr_active = true
	xr_player.visible = true
	xr_player.process_mode = Node.PROCESS_MODE_INHERIT
	desktop_player.call("set_active", false)
	xr_camera.make_current()
	get_viewport().use_xr = true
	_xr_started_at_ms = Time.get_ticks_msec()
	_next_pose_log_ms = _xr_started_at_ms
	set_process(true)
	print("[XR] OpenXR initialized successfully")

	if openxr_interface.has_signal("session_begun"):
		openxr_interface.session_begun.connect(_on_session_begun)
	if openxr_interface.has_signal("session_stopping"):
		openxr_interface.session_stopping.connect(_on_session_stopping)

	var right_controller: XRController3D = xr_origin.get_node("RightController")
	right_controller.button_pressed.connect(_on_right_controller_button_pressed)
	xr_mode_changed.emit(true)


func _process(_delta: float) -> void:
	var head := XRServer.get_tracker(&"head") as XRPositionalTracker
	var pose := head.get_pose(&"default") if head else null
	if not _spawn_aligned:
		_try_align_spawn(pose)

	var now := Time.get_ticks_msec()
	if _passthrough_start_deadline_ms > 0 and now >= _passthrough_start_deadline_ms:
		_passthrough_start_deadline_ms = 0
		var extension := Engine.get_singleton("OpenXRFbPassthroughExtension")
		if not extension.call("is_passthrough_started"):
			push_warning("[XR] App passthrough failed to start; restoring the virtual room")
			set_passthrough_enabled(false)
	if now >= _next_pose_log_ms:
		_next_pose_log_ms = now + POSE_LOG_INTERVAL_MS
		_log_pose(pose, (now - _xr_started_at_ms) / 1000.0)


func _try_align_spawn(pose: XRPose) -> void:
	if not pose or not pose.has_tracking_data or pose.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_HIGH:
		return
	# Stage space is relative to the play area. Map the launch pose to the room's
	# spawn point while keeping the tracked floor height, pitch, and roll.
	if Vector2(pose.transform.basis.z.x, pose.transform.basis.z.z).length_squared() < 0.04:
		return
	XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
	_spawn_aligned = true
	print("[XR] Room spawn aligned at %s with tracked eye height %.2f m; active camera: %s" % [
		xr_player.global_position, pose.transform.origin.y, get_viewport().get_camera_3d().name,
	])


func _log_pose(pose: XRPose, elapsed: float) -> void:
	var confidence := "none"
	var tracking_position := "unavailable"
	var world_position := "unavailable"
	if pose and pose.has_tracking_data and pose.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_NONE:
		confidence = "high" if pose.tracking_confidence == XRPose.XR_TRACKING_CONFIDENCE_HIGH else "low"
		tracking_position = str(pose.transform.origin)
		var tracked_position := pose.transform.origin * XRServer.world_scale
		world_position = str(xr_origin.to_global(XRServer.get_reference_frame() * tracked_position))
	print("[XR Pose] t=%.1fs confidence=%s aligned=%s head_world=%s head_stage=%s rig_world=%s" % [
		elapsed, confidence, _spawn_aligned, world_position, tracking_position, xr_origin.global_position,
	])


func _exit_tree() -> void:
	_stop_environment_depth()
	if _xr_active and openxr_interface:
		openxr_interface.uninitialize()


func _activate_desktop() -> void:
	_xr_active = false
	get_viewport().use_xr = false
	get_viewport().transparent_bg = false
	xr_player.visible = false
	xr_player.process_mode = Node.PROCESS_MODE_DISABLED
	desktop_player.call("set_active", true)
	if world_environment.environment:
		world_environment.environment.background_color.a = 1.0
	xr_mode_changed.emit(false)


func _on_right_controller_button_pressed(_action_name: String) -> void:
	# EnvironmentDepthDebugger owns A/B while it is installed. Keep this
	# connection for backwards-compatible scenes without the debugger.
	pass


func set_passthrough_enabled(enabled: bool, keep_room_visible := false) -> bool:
	if not _xr_active or not allow_passthrough:
		return false
	if _passthrough_enabled == enabled:
		return true

	var environment := world_environment.environment
	if not enabled:
		_passthrough_start_deadline_ms = 0
		_stop_environment_depth()
		openxr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
		environment.background_mode = _vr_background_mode
		environment.background_color = _vr_background_color
		get_viewport().transparent_bg = _vr_transparent_bg
		for node in _passthrough_hidden:
			if is_instance_valid(node):
				node.show()
		_passthrough_hidden.clear()
		_passthrough_enabled = false
		print("[XR] App passthrough off")
		return true

	if not Engine.has_singleton("OpenXRFbPassthroughExtension"):
		push_warning("[XR] OpenXR Vendors passthrough singleton is unavailable")
		return false
	var passthrough_extension := Engine.get_singleton("OpenXRFbPassthroughExtension")
	if not passthrough_extension.call("is_passthrough_supported"):
		push_warning("[XR] The active OpenXR runtime does not support Meta passthrough")
		return false

	var supported_modes := openxr_interface.get_supported_environment_blend_modes()
	if not supported_modes.has(XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND):
		push_warning("[XR] Alpha-blend environment mode is unavailable; passthrough remains off")
		return false

	_vr_background_mode = environment.background_mode
	_vr_background_color = environment.background_color
	_vr_transparent_bg = get_viewport().transparent_bg
	get_viewport().transparent_bg = true
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.0, 0.0, 0.0, 0.0)
	openxr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
	# Opaque room surfaces would cover the compositor's camera image.
	if not keep_room_visible:
		for path in passthrough_hidden_paths:
			var node := get_node_or_null(path) as Node3D
			if node and node.visible:
				node.hide()
				_passthrough_hidden.append(node)
	_passthrough_enabled = true
	_passthrough_start_deadline_ms = Time.get_ticks_msec() + PASSTHROUGH_START_TIMEOUT_MS
	_start_environment_depth()
	print("[XR] App passthrough requested")
	return true


func _on_session_begun() -> void:
	print("[XR] OpenXR session begun")
	_next_pose_log_ms = Time.get_ticks_msec()
	set_process(true)
	_report_hand_tracking()
	_start_environment_depth()


func _on_session_stopping() -> void:
	print("[XR] OpenXR session stopping")
	set_process(false)
	_stop_environment_depth()


func _start_environment_depth() -> void:
	if not request_environment_depth or not _environment_depth_debug_active:
		return

	if not Engine.has_singleton("OpenXRMetaEnvironmentDepthExtension"):
		push_warning("[XR] Meta environment-depth singleton is unavailable")
		return
	_depth_extension = Engine.get_singleton("OpenXRMetaEnvironmentDepthExtension")

	if not _depth_extension.call("is_environment_depth_supported"):
		push_warning("[XR] Meta environment depth is unsupported on this runtime/device")
		return

	if not _depth_extension.call("is_environment_depth_started"):
		_depth_extension.call("start_environment_depth")
		print("[XR] Meta environment depth start requested")


func set_debug_passthrough(depth_enabled: bool, hand_mesh_enabled: bool) -> void:
	_environment_depth_debug_active = depth_enabled
	if not _xr_active:
		return
	if not depth_enabled:
		_stop_environment_depth()
	set_passthrough_enabled(depth_enabled or hand_mesh_enabled, true)
	if depth_enabled:
		_start_environment_depth()


func is_passthrough_requested() -> bool:
	return _passthrough_enabled


func get_environment_depth_status() -> String:
	if not _xr_active:
		return "Desktop / unavailable"
	if not Engine.has_singleton("OpenXRMetaEnvironmentDepthExtension"):
		return "Plugin singleton missing"
	if not _depth_extension:
		_depth_extension = Engine.get_singleton("OpenXRMetaEnvironmentDepthExtension")
	if not _depth_extension.call("is_environment_depth_supported"):
		return "Unsupported by runtime"
	if _depth_extension.call("is_environment_depth_started"):
		# The shader checks frame availability on the GPU. Godot's global
		# shader parameter getter is editor-only.
		return "Provider started"
	return "Available / stopped"


func _stop_environment_depth() -> void:
	if _depth_extension and _depth_extension.call("is_environment_depth_started"):
		_depth_extension.call("stop_environment_depth")
		print("[XR] Meta environment depth stopped")


func _report_hand_tracking() -> void:
	var hand_trackers := XRServer.get_trackers(XRServer.TRACKER_HAND)
	if hand_trackers.is_empty():
		push_warning("[XR] No hand trackers are currently active")
	else:
		print("[XR] Active hand trackers: %s" % [hand_trackers.keys()])

