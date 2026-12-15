class_name XRRuntime
extends Node

enum Mode { NON_PTE, PTE }
signal mode_changed(active: Mode, status: String)

var requested_mode := Mode.PTE
var active_mode := Mode.NON_PTE
var mode_status := "Non-PTE"
var _session_active := false

const PASSTHROUGH_START_TIMEOUT_MS := 1500

@export var xr_player_path: NodePath
@export var desktop_player_path: NodePath
@export var world_environment_path: NodePath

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
var _vr_background_mode: Environment.BGMode
var _vr_background_color: Color
var _vr_transparent_bg: bool


func _ready() -> void:
	set_process(false)
	var right := xr_origin.get_node("RightController") as XRController3D
	right.button_pressed.connect(_on_right_button_pressed)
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
			_report(Mode.PTE, "PTE")
		elif Time.get_ticks_msec() >= _passthrough_start_deadline_ms:
			push_warning("[XR] Mesh passthrough failed to start. Restoring opaque VR.")
			_disable_mesh_passthrough()
			_report(Mode.NON_PTE, "Non-PTE · Passthrough unavailable")
	if _spawn_aligned and _passthrough_start_deadline_ms == 0:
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
	_session_active = true
	select_mode(requested_mode)
	set_process(true)


func _on_session_stopping() -> void:
	_session_active = false
	set_process(false)
	_disable_mesh_passthrough()
	_report(Mode.NON_PTE, "Non-PTE")


func _report(active: Mode, status: String) -> void:
	active_mode = active
	mode_status = status
	mode_changed.emit(active, status)


func _on_right_button_pressed(action: StringName) -> void:
	if not _session_active or action != &"ax_button":
		return
	select_mode(Mode.NON_PTE if requested_mode == Mode.PTE else Mode.PTE)


func select_mode(mode: Mode) -> void:
	requested_mode = mode
	if mode == Mode.NON_PTE or not _session_active:
		_disable_mesh_passthrough()
		_report(Mode.NON_PTE, "Non-PTE" if mode == Mode.NON_PTE else "Non-PTE · XR unavailable")
		return
	_enable_mesh_passthrough()
	if not _passthrough:
		_report(Mode.NON_PTE, "Non-PTE · Passthrough unavailable")
	elif _passthrough_start_deadline_ms:
		_report(Mode.NON_PTE, "Starting PTE…")
		set_process(true)
	else:
		_report(Mode.PTE, "PTE")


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


func _disable_mesh_passthrough() -> void:
	# Release the color LUTs while the OpenXR session is still alive.
	passthrough_color.end_session()
	if not _passthrough:
		return
	_openxr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	world_environment.environment.background_mode = _vr_background_mode
	world_environment.environment.background_color = _vr_background_color
	get_viewport().transparent_bg = _vr_transparent_bg
	mesh_passthrough.set_enabled(false)
	_passthrough = null
	_passthrough_start_deadline_ms = 0
