class_name XRRuntime
extends Node

signal xr_mode_changed(enabled: bool)

@export var xr_player_path: NodePath
@export var desktop_player_path: NodePath
@export var world_environment_path: NodePath
@export var request_passthrough := true
@export var request_environment_depth := true

@onready var xr_player: Node3D = get_node(xr_player_path)
@onready var desktop_player: CharacterBody3D = get_node(desktop_player_path)
@onready var world_environment: WorldEnvironment = get_node(world_environment_path)

var openxr_interface: XRInterface
var _depth_extension: Object
var _xr_active := false


func _ready() -> void:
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
	get_viewport().use_xr = true
	xr_player.visible = true
	xr_player.process_mode = Node.PROCESS_MODE_INHERIT
	desktop_player.call("set_active", false)
	print("[XR] OpenXR initialized successfully")

	if openxr_interface.has_signal("session_begun"):
		openxr_interface.session_begun.connect(_on_session_begun)
	if openxr_interface.has_signal("session_stopping"):
		openxr_interface.session_stopping.connect(_on_session_stopping)

	_configure_passthrough()
	xr_mode_changed.emit(true)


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


func _configure_passthrough() -> void:
	if not request_passthrough:
		print("[XR] Passthrough was disabled by project configuration")
		return

	var passthrough_extension := Engine.get_singleton("OpenXRFbPassthroughExtension")
	if passthrough_extension == null:
		push_warning("[XR] OpenXR Vendors passthrough singleton is unavailable")
		return

	if not passthrough_extension.call("is_passthrough_supported"):
		push_warning("[XR] The active OpenXR runtime does not support Meta passthrough")
		return

	var supported_modes := openxr_interface.get_supported_environment_blend_modes()
	if not supported_modes.has(XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND):
		push_warning("[XR] Alpha-blend environment mode is unavailable; passthrough remains off")
		return

	get_viewport().transparent_bg = true
	world_environment.environment.background_mode = Environment.BG_COLOR
	world_environment.environment.background_color = Color(0.0, 0.0, 0.0, 0.0)
	openxr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
	print("[XR] Reconstruction passthrough configured")


func _on_session_begun() -> void:
	print("[XR] OpenXR session begun")
	_report_hand_tracking()
	_start_environment_depth()


func _on_session_stopping() -> void:
	print("[XR] OpenXR session stopping")
	_stop_environment_depth()


func _start_environment_depth() -> void:
	if not request_environment_depth:
		return

	_depth_extension = Engine.get_singleton("OpenXRMetaEnvironmentDepthExtension")
	if _depth_extension == null:
		push_warning("[XR] Meta environment-depth singleton is unavailable")
		return

	if not _depth_extension.call("is_environment_depth_supported"):
		push_warning("[XR] Meta environment depth is unsupported on this runtime/device")
		return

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

