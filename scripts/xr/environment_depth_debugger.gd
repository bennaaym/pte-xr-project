class_name EnvironmentDepthDebugger
extends Node

const MODE_NAMES := ["Normal VR", "Environment depth", "Binary mask", "Debug overlay", "PTE", "Hand mesh", "Upper body mesh"]
const HAND_MESH_MODE := 5
const UPPER_BODY_MODE := 6
const FILTER_NAMES := ["Nearest", "Bilinear", "PCF 3x3"]
const DEFAULT_MAXIMUM_DISTANCE := 0.75
const DEFAULT_DEPTH_BIAS := 0.02

@export var runtime_path: NodePath
@export var overlay_path: NodePath
@export var cutout_path: NodePath
@export var panel_path: NodePath
@export var right_controller_path: NodePath
@export var hand_mesh_path: NodePath

@onready var runtime := get_node_or_null(runtime_path) as XRRuntime
@onready var overlay := get_node_or_null(overlay_path) as MeshInstance3D
@onready var cutout := get_node_or_null(cutout_path) as MeshInstance3D
@onready var panel := get_node_or_null(panel_path) as Node3D
@onready var right_controller := get_node_or_null(right_controller_path) as XRController3D
@onready var hand_mesh := get_node_or_null(hand_mesh_path) as HandMeshPassthrough

var panel_label: Label3D

var mode := 0
var maximum_distance := DEFAULT_MAXIMUM_DISTANCE
var depth_bias := DEFAULT_DEPTH_BIAS
var environment_filter := 1
var _show_sensor_depth := false
var _material: ShaderMaterial
var _cutout_material: ShaderMaterial
var _next_stick_change_ms := 0


func _ready() -> void:
	if panel:
		panel_label = panel.get_node_or_null("Status") as Label3D
	if not (runtime and overlay and cutout and panel_label and right_controller and hand_mesh):
		push_warning("[Depth Debug] Missing scene nodes. Environment depth controls are disabled.")
		set_process(false)
		set_process_unhandled_key_input(false)
		return
	_material = overlay.material_override as ShaderMaterial
	_cutout_material = cutout.material_override as ShaderMaterial
	overlay.visible = false
	cutout.visible = false
	right_controller.button_pressed.connect(_on_controller_button)
	_apply_settings()
	set_process(true)


func _process(_delta: float) -> void:
	if mode >= HAND_MESH_MODE:
		hand_mesh.set_enabled(runtime.is_passthrough_requested(), mode == UPPER_BODY_MODE)
	elif mode > 0 and get_viewport().use_xr:
		_update_play_space()
	if mode > 0 and mode < HAND_MESH_MODE and right_controller.get_has_tracking_data():
		var stick := right_controller.get_vector2(&"primary")
		var now := Time.get_ticks_msec()
		if now >= _next_stick_change_ms:
			if abs(stick.y) > 0.7:
				maximum_distance = clampf(maximum_distance + signf(stick.y) * 0.25, 0.25, 10.0)
				_next_stick_change_ms = now + 180
				_apply_settings()
			elif abs(stick.x) > 0.7:
				depth_bias = clampf(depth_bias + signf(stick.x) * 0.005, -0.2, 0.2)
				_next_stick_change_ms = now + 180
				_apply_settings()
	_update_panel()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_M:
			set_mode((mode + 1) % MODE_NAMES.size())
		KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
			set_mode(event.physical_keycode - KEY_0)
		KEY_UP:
			maximum_distance = clampf(maximum_distance + 0.25, 0.25, 10.0)
			_apply_settings()
		KEY_DOWN:
			maximum_distance = clampf(maximum_distance - 0.25, 0.25, 10.0)
			_apply_settings()
		KEY_RIGHT:
			depth_bias = clampf(depth_bias + 0.005, -0.2, 0.2)
			_apply_settings()
		KEY_LEFT:
			depth_bias = clampf(depth_bias - 0.005, -0.2, 0.2)
			_apply_settings()
		KEY_F:
			environment_filter = (environment_filter + 1) % FILTER_NAMES.size()
			_apply_settings()
		KEY_T:
			_toggle_sensor_depth()
		KEY_R:
			reset_parameters()
		KEY_P:
			panel.visible = not panel.visible


func _on_controller_button(action_name: String) -> void:
	if action_name == "ax_button":
		set_mode((mode + 1) % MODE_NAMES.size())
	elif action_name == "by_button":
		reset_parameters()
	elif action_name == "primary_click":
		_toggle_sensor_depth()


func _toggle_sensor_depth() -> void:
	if mode == 1:
		_show_sensor_depth = not _show_sensor_depth
		_apply_settings()


func set_mode(value: int) -> void:
	if not (runtime and overlay and cutout and hand_mesh):
		return
	mode = clampi(value, 0, MODE_NAMES.size() - 1)
	overlay.visible = mode > 0 and mode < 4
	cutout.visible = mode == 4
	var depth_enabled := mode > 0 and mode < HAND_MESH_MODE
	var mesh_enabled := mode >= HAND_MESH_MODE
	if not mesh_enabled:
		hand_mesh.set_enabled(false)
	runtime.set_debug_passthrough(depth_enabled, mesh_enabled)
	if mesh_enabled:
		hand_mesh.set_enabled(runtime.is_passthrough_requested(), mode == UPPER_BODY_MODE)
	if depth_enabled and get_viewport().use_xr:
		_update_play_space()
	_apply_settings()
	print("[Depth Debug] Mode %d: %s" % [mode, MODE_NAMES[mode]])


func reset_parameters() -> void:
	maximum_distance = DEFAULT_MAXIMUM_DISTANCE
	depth_bias = DEFAULT_DEPTH_BIAS
	environment_filter = 1
	_show_sensor_depth = false
	_apply_settings()


func _update_play_space() -> void:
	# The depth extension's view poses are relative to OpenXR play space.
	# Undo both the room placement and Godot's reference-frame recentering.
	var world_from_play := runtime.xr_origin.global_transform * XRServer.get_reference_frame()
	var play_from_world := Projection(world_from_play.affine_inverse())
	_material.set_shader_parameter("play_from_world", play_from_world)
	_cutout_material.set_shader_parameter("play_from_world", play_from_world)


func _apply_settings() -> void:
	if not _material:
		return
	_material.set_shader_parameter("visualization_mode", clampi(mode, 1, 3))
	_material.set_shader_parameter("maximum_cutout_distance", maximum_distance)
	_material.set_shader_parameter("depth_bias_m", depth_bias)
	_material.set_shader_parameter("environment_filter", environment_filter)
	_material.set_shader_parameter("show_sensor_depth", _show_sensor_depth)
	if _cutout_material:
		_cutout_material.set_shader_parameter("maximum_cutout_distance", maximum_distance)
		_cutout_material.set_shader_parameter("depth_bias_m", depth_bias)
		_cutout_material.set_shader_parameter("environment_filter", environment_filter)
	_update_panel()


func _update_panel() -> void:
	if not panel_label or not runtime:
		return
	var max_bar := _bar((maximum_distance - 0.25) / 9.75)
	var bias_bar := _bar((depth_bias + 0.2) / 0.4)
	var mode_label: String = MODE_NAMES[mode]
	if mode == 1:
		mode_label += " (sensor)" if _show_sensor_depth else " (reprojected)"
	if mode >= HAND_MESH_MODE:
		var body_status := ""
		if mode == UPPER_BODY_MODE:
			body_status = "Body    %s\n" % hand_mesh.upper_body.status
		panel_label.text = (
			"PASSTHROUGH DEBUGGER\n"
			+ "Mode  %d  %s\n" % [mode, mode_label]
			+ "Hands   %s\n" % hand_mesh.get_status()
			+ body_status
			+ "FPS     %d\n\n" % Engine.get_frames_per_second()
			+ "Put controllers down to show hands\n"
			+ "Pick up right controller and press A for next mode"
		)
		return
	panel_label.text = (
		"ENVIRONMENT DEPTH DEBUGGER\n"
		+ "Mode  %d  %s\n" % [mode, mode_label]
		+ "Max   %s  %.2f m\n" % [max_bar, maximum_distance]
		+ "Bias  %s  %+.3f m\n" % [bias_bar, depth_bias]
		+ "Filter  %s\n" % FILTER_NAMES[environment_filter]
		+ "Depth   %s\n" % runtime.get_environment_depth_status()
		+ "FPS     %d\n\n" % Engine.get_frames_per_second()
		+ "Modes   [0] [1] [2] [3] [4] [5] [6]\n"
		+ "A / M: mode   [ RESET: B / R ]\n"
		+ "Right stick / arrows: max + bias\n"
		+ ("Stick click / T: switch depth view" if mode == 1 else "F: filter   P: panel")
	)


func _bar(value: float) -> String:
	var filled := clampi(roundi(clampf(value, 0.0, 1.0) * 10.0), 0, 10)
	return "[" + "=".repeat(filled) + "-".repeat(10 - filled) + "]"
