class_name XRRuntime
extends Node

const PASSTHROUGH_START_TIMEOUT_MS := 1500
const ENVIRONMENT_DEPTH_START_TIMEOUT_MS := 3000
const ENVIRONMENT_DEPTH_SINGLETON := "OpenXRMetaEnvironmentDepthExtension"
const SCENE_PERMISSION := "com.oculus.permission.USE_SCENE"

@export var xr_player_path: NodePath
@export var desktop_player_path: NodePath
@export var world_environment_path: NodePath
## Refine the body cutout with the headset depth sensor when the runtime supports it.
@export var use_environment_depth := true

@onready var xr_player: Node3D = get_node(xr_player_path)
@onready var xr_origin: XROrigin3D = xr_player.get_node("XROrigin3D")
@onready var xr_camera: XRCamera3D = xr_origin.get_node("XRCamera3D")
@onready var mesh_passthrough: HandMeshPassthrough = xr_origin.get_node("HandMeshPassthrough")
@onready var passthrough_color: PassthroughColorController = get_node("../PassthroughColor")
@onready var desktop_player: CharacterBody3D = get_node(desktop_player_path)
@onready var world_environment: WorldEnvironment = get_node(world_environment_path)

var _openxr: OpenXRInterface
var _passthrough: Object
var _spawn_aligned := false
var _passthrough_start_deadline_ms := 0
var _environment_depth: Object
var _environment_depth_deadline_ms := 0
var _awaiting_scene_permission := false
var _vr_background_mode: Environment.BGMode
var _vr_background_color: Color
var _vr_transparent_bg: bool


func _ready() -> void:
	set_process(false)
	if DisplayServer.get_name() == "headless":
		_activate_desktop()
		return

	var interface := XRServer.find_interface("OpenXR") as OpenXRInterface
	if not interface or not interface.initialize():
		_activate_desktop()
		return

	_openxr = interface
	xr_player.show()
	xr_player.process_mode = Node.PROCESS_MODE_INHERIT
	desktop_player.call("set_active", false)
	xr_camera.make_current()
	get_viewport().use_xr = true
	_openxr.session_begun.connect(_on_session_begun)
	_openxr.session_stopping.connect(_on_session_stopping)


func _process(_delta: float) -> void:
	if not _spawn_aligned:
		_try_align_spawn()
	if _passthrough_start_deadline_ms > 0:
		if _passthrough.call("is_passthrough_started"):
			_passthrough_start_deadline_ms = 0
			passthrough_color.begin_session(_passthrough, xr_origin, xr_camera)
		elif Time.get_ticks_msec() >= _passthrough_start_deadline_ms:
			push_warning("[XR] Mesh passthrough failed to start. Restoring opaque VR.")
			_disable_mesh_passthrough()
	if _environment_depth_deadline_ms > 0:
		_poll_environment_depth()
	if _spawn_aligned and _passthrough_start_deadline_ms == 0 and _environment_depth_deadline_ms == 0:
		set_process(false)


func _try_align_spawn() -> void:
	var head := XRServer.get_tracker(&"head") as XRPositionalTracker
	var pose := head.get_pose(&"default") if head else null
	if not pose or not pose.has_tracking_data or pose.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_HIGH:
		return
	# Stage space is relative to the play area. Center the room on the initial
	# tracked pose while preserving the tracked floor height and head tilt.
	if Vector2(pose.transform.basis.z.x, pose.transform.basis.z.z).length_squared() < 0.04:
		return
	XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
	_spawn_aligned = true


func _on_session_begun() -> void:
	_enable_mesh_passthrough()
	set_process(true)


func _on_session_stopping() -> void:
	set_process(false)
	_disable_mesh_passthrough()


func _exit_tree() -> void:
	if _openxr:
		_disable_mesh_passthrough()
		_openxr.uninitialize()


func _activate_desktop() -> void:
	get_viewport().use_xr = false
	get_viewport().transparent_bg = false
	xr_player.hide()
	xr_player.process_mode = Node.PROCESS_MODE_DISABLED
	desktop_player.call("set_active", true)


func _enable_mesh_passthrough() -> void:
	if _passthrough or not Engine.has_singleton("OpenXRFbPassthroughExtension"):
		return
	var extension := Engine.get_singleton("OpenXRFbPassthroughExtension")
	if not extension.call("is_passthrough_supported"):
		return
	if not _openxr.get_supported_environment_blend_modes().has(XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND):
		return

	var environment := world_environment.environment
	_vr_background_mode = environment.background_mode
	_vr_background_color = environment.background_color
	_vr_transparent_bg = get_viewport().transparent_bg
	mesh_passthrough.set_enabled(true)
	get_viewport().transparent_bg = true
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.0, 0.0, 0.0, 0.0)
	_openxr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
	_passthrough = extension
	_passthrough_start_deadline_ms = Time.get_ticks_msec() + PASSTHROUGH_START_TIMEOUT_MS
	_start_environment_depth()


func _disable_mesh_passthrough() -> void:
	# Release the color LUTs while the OpenXR session is still alive.
	passthrough_color.end_session()
	if not _passthrough:
		return
	_stop_environment_depth()
	_openxr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	world_environment.environment.background_mode = _vr_background_mode
	world_environment.environment.background_color = _vr_background_color
	get_viewport().transparent_bg = _vr_transparent_bg
	mesh_passthrough.set_enabled(false)
	_passthrough = null
	_passthrough_start_deadline_ms = 0


func _start_environment_depth() -> void:
	if not use_environment_depth or _environment_depth or not _passthrough:
		return
	if not Engine.has_singleton(ENVIRONMENT_DEPTH_SINGLETON):
		return
	var extension := Engine.get_singleton(ENVIRONMENT_DEPTH_SINGLETON)
	if not extension.call("is_environment_depth_supported"):
		return
	if OS.get_name() == "Android" and not OS.get_granted_permissions().has(SCENE_PERMISSION):
		# Environment depth reads spatial data, which needs the scene permission.
		if not _awaiting_scene_permission:
			_awaiting_scene_permission = true
			get_tree().on_request_permissions_result.connect(_on_permission_result)
			OS.request_permission(SCENE_PERMISSION)
		return
	extension.call("start_environment_depth")
	_environment_depth = extension
	_environment_depth_deadline_ms = Time.get_ticks_msec() + ENVIRONMENT_DEPTH_START_TIMEOUT_MS
	set_process(true)


func _poll_environment_depth() -> void:
	if _environment_depth.call("is_environment_depth_started"):
		_environment_depth_deadline_ms = 0
		# The cutout needs the hands in the depth map. Removal only applies once depth runs.
		if _environment_depth.call("is_hand_removal_supported"):
			_environment_depth.call("set_hand_removal_enabled", false)
		mesh_passthrough.environment_depth_active = true
		print("[XR] Environment depth active. Cutouts follow the depth sensor.")
	elif Time.get_ticks_msec() >= _environment_depth_deadline_ms:
		push_warning("[XR] Environment depth failed to start. Using tracked proxy cutouts only.")
		_stop_environment_depth()


func _stop_environment_depth() -> void:
	mesh_passthrough.environment_depth_active = false
	_environment_depth_deadline_ms = 0
	if not _environment_depth:
		return
	if _environment_depth.call("is_environment_depth_started"):
		_environment_depth.call("stop_environment_depth")
	_environment_depth = null


func _on_permission_result(permission: String, granted: bool) -> void:
	if permission != SCENE_PERMISSION:
		return
	_awaiting_scene_permission = false
	get_tree().on_request_permissions_result.disconnect(_on_permission_result)
	if granted:
		_start_environment_depth()
	else:
		push_warning("[XR] Scene permission denied. Using tracked proxy cutouts only.")
