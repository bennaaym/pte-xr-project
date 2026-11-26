class_name XRRuntime
extends Node

signal xr_mode_changed(enabled: bool)
signal view_mode_changed(mode: ViewMode)

## VIRTUAL: opaque virtual room. BODY_PASSTHROUGH: the virtual room stays and
## the passthrough camera image is shown only on body proxy meshes (Meta
## passthrough geometry, see PassthroughBody). ROOM_PASSTHROUGH: the room shell
## is hidden and the whole real room is visible.
enum ViewMode { VIRTUAL, BODY_PASSTHROUGH, ROOM_PASSTHROUGH }

const POSE_LOG_INTERVAL_MS := 1000
const PASSTHROUGH_START_TIMEOUT_MS := 1500
# Preloaded so this script does not depend on the editor's class_name cache.
const PassthroughBodyScript := preload("res://scripts/xr/passthrough_body.gd")
## Passthrough must stop before it can restart with a different layer purpose.
const PASSTHROUGH_RESTART_DELAY_S := 0.5

@export var xr_player_path: NodePath
@export var desktop_player_path: NodePath
@export var world_environment_path: NodePath
@export var allow_passthrough := true
@export var passthrough_hidden_paths: Array[NodePath] = []
## Depth occlusion for ROOM_PASSTHROUGH.
@export var request_environment_depth := true

@onready var xr_player: Node3D = get_node(xr_player_path)
@onready var xr_origin: XROrigin3D = xr_player.get_node("XROrigin3D")
@onready var xr_camera: XRCamera3D = xr_origin.get_node("XRCamera3D")
@onready var desktop_player: CharacterBody3D = get_node(desktop_player_path)
@onready var world_environment: WorldEnvironment = get_node(world_environment_path)
@onready var passthrough_body: PassthroughBodyScript = xr_origin.get_node_or_null("PassthroughBody")
@onready var depth_occluder: Node3D = xr_camera.get_node_or_null("EnvironmentDepth")

var openxr_interface: XRInterface
var _depth_extension: Object
var _xr_active := false
var _spawn_aligned := false
var _xr_started_at_ms: int
var _next_pose_log_ms: int
var view_mode := ViewMode.VIRTUAL
var _mode_label: Label3D
var _mode_label_hide_ms := 0
var _passthrough_start_deadline_ms := 0
var _passthrough_hidden: Array[Node3D] = []
var _vr_background_mode: Environment.BGMode
var _vr_background_color: Color
var _vr_transparent_bg: bool
var _layer_purpose_logged := false
var _switching := false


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
	var left_controller: XRController3D = xr_origin.get_node("LeftController")
	left_controller.button_pressed.connect(_on_left_controller_button_pressed)
	_create_mode_label()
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
			set_view_mode(ViewMode.VIRTUAL)
	if view_mode != ViewMode.VIRTUAL and not _layer_purpose_logged:
		var passthrough := Engine.get_singleton("OpenXRFbPassthroughExtension")
		if passthrough.call("is_passthrough_started"):
			_layer_purpose_logged = true
			# 1 = reconstruction (whole room), 2 = projected (geometry only).
			print("[XR] Passthrough running, layer purpose %s" % passthrough.call("get_current_layer_purpose"))
	if _mode_label and _mode_label.visible and now >= _mode_label_hide_ms:
		_mode_label.visible = false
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


# Right A: passthrough body on/off. Right B: body parts. Left X: whole-room passthrough on/off.
func _on_right_controller_button_pressed(action_name: String) -> void:
	if action_name == "ax_button":
		set_view_mode(ViewMode.VIRTUAL if view_mode == ViewMode.BODY_PASSTHROUGH else ViewMode.BODY_PASSTHROUGH)
	elif action_name == "by_button":
		if view_mode == ViewMode.BODY_PASSTHROUGH and passthrough_body:
			passthrough_body.cycle_parts()
		_show_mode_label()


func _on_left_controller_button_pressed(action_name: String) -> void:
	if action_name == "ax_button":
		set_view_mode(ViewMode.VIRTUAL if view_mode == ViewMode.ROOM_PASSTHROUGH else ViewMode.ROOM_PASSTHROUGH)


func _create_mode_label() -> void:
	_mode_label = Label3D.new()
	_mode_label.name = "ModeLabel"
	_mode_label.position = Vector3(0.0, -0.12, -0.7)
	_mode_label.pixel_size = 0.0007
	_mode_label.font_size = 48
	_mode_label.outline_size = 12
	_mode_label.no_depth_test = true
	_mode_label.fixed_size = false
	_mode_label.render_priority = 10
	_mode_label.visible = false
	xr_camera.add_child(_mode_label)


func _show_mode_label() -> void:
	if not _mode_label:
		return
	var text: String
	match view_mode:
		ViewMode.VIRTUAL:
			text = "Virtual room"
		ViewMode.BODY_PASSTHROUGH:
			text = "Passthrough body: %s" % (passthrough_body.get_parts_name() if passthrough_body else "?")
		ViewMode.ROOM_PASSTHROUGH:
			text = "Room passthrough"
	_mode_label.text = text
	_mode_label.visible = true
	_mode_label_hide_ms = Time.get_ticks_msec() + 2500


func set_passthrough_enabled(enabled: bool) -> bool:
	return set_view_mode(ViewMode.ROOM_PASSTHROUGH if enabled else ViewMode.VIRTUAL)


func set_view_mode(next_mode: ViewMode) -> bool:
	if not _xr_active or not allow_passthrough or _switching:
		return false
	if next_mode == view_mode:
		return true
	if next_mode == ViewMode.BODY_PASSTHROUGH and not (passthrough_body and PassthroughBodyScript.is_supported()):
		push_warning("[XR] Passthrough geometry is unavailable; skipping the passthrough body")
		return false
	if view_mode != ViewMode.VIRTUAL and next_mode != ViewMode.VIRTUAL:
		# The body uses a projected passthrough layer and the room a full one.
		_switch_via_virtual(next_mode)
		return true

	# Geometry proxies must exist before passthrough starts, so the plugin
	# creates a projected layer for them instead of the full-room one.
	if passthrough_body:
		passthrough_body.set_active(next_mode == ViewMode.BODY_PASSTHROUGH)
	if view_mode == ViewMode.VIRTUAL and not _start_passthrough():
		if passthrough_body:
			passthrough_body.set_active(false)
		return false

	_set_room_shell_hidden(next_mode == ViewMode.ROOM_PASSTHROUGH)
	view_mode = next_mode
	_layer_purpose_logged = false
	if next_mode == ViewMode.VIRTUAL:
		_stop_passthrough()
	if _wants_environment_depth():
		_start_environment_depth()
	else:
		_stop_environment_depth()
	if depth_occluder:
		depth_occluder.visible = next_mode == ViewMode.ROOM_PASSTHROUGH
	print("[XR] View mode: %s" % ViewMode.keys()[next_mode])
	_show_mode_label()
	view_mode_changed.emit(next_mode)
	return true


func _switch_via_virtual(next_mode: ViewMode) -> void:
	set_view_mode(ViewMode.VIRTUAL)
	_switching = true
	await get_tree().create_timer(PASSTHROUGH_RESTART_DELAY_S).timeout
	_switching = false
	set_view_mode(next_mode)


func _start_passthrough() -> bool:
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

	var environment := world_environment.environment
	_vr_background_mode = environment.background_mode
	_vr_background_color = environment.background_color
	_vr_transparent_bg = get_viewport().transparent_bg
	get_viewport().transparent_bg = true
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.0, 0.0, 0.0, 0.0)
	openxr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
	_passthrough_start_deadline_ms = Time.get_ticks_msec() + PASSTHROUGH_START_TIMEOUT_MS
	print("[XR] App passthrough requested")
	return true


func _stop_passthrough() -> void:
	_passthrough_start_deadline_ms = 0
	var environment := world_environment.environment
	openxr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	environment.background_mode = _vr_background_mode
	environment.background_color = _vr_background_color
	get_viewport().transparent_bg = _vr_transparent_bg
	print("[XR] App passthrough off")


func _set_room_shell_hidden(hidden: bool) -> void:
	if not hidden:
		for node in _passthrough_hidden:
			if is_instance_valid(node):
				node.show()
		_passthrough_hidden.clear()
		return
	# Opaque room surfaces would cover the compositor's camera image.
	for path in passthrough_hidden_paths:
		var node := get_node_or_null(path) as Node3D
		if node and node.visible:
			node.hide()
			_passthrough_hidden.append(node)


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


func _wants_environment_depth() -> bool:
	return view_mode == ViewMode.ROOM_PASSTHROUGH and request_environment_depth


func _is_environment_depth_supported() -> bool:
	if not Engine.has_singleton("OpenXRMetaEnvironmentDepthExtension"):
		return false
	_depth_extension = Engine.get_singleton("OpenXRMetaEnvironmentDepthExtension")
	return _depth_extension.call("is_environment_depth_supported")


func _is_environment_depth_started() -> bool:
	return _depth_extension != null and _depth_extension.call("is_environment_depth_started")


func _start_environment_depth() -> void:
	if not _wants_environment_depth():
		return
	if not _is_environment_depth_supported():
		push_warning("[XR] Meta environment depth is unsupported on this runtime/device")
		return

	if not _depth_extension.call("is_environment_depth_started"):
		_depth_extension.call("start_environment_depth")
		print("[XR] Meta environment depth start requested")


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
