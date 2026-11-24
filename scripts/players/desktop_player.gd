class_name DesktopPlayer
extends CharacterBody3D

@export_category("Movement")
@export_range(0.5, 10.0, 0.1) var walk_speed: float = 2.5
@export_range(1.0, 4.0, 0.1) var sprint_multiplier: float = 1.8
@export_range(0.0005, 0.01, 0.0001) var mouse_sensitivity: float = 0.0025
@export_range(10.0, 89.0, 1.0) var pitch_limit_degrees: float = 85.0

@onready var camera_pivot: Node3D = $CameraPivot
@onready var camera: Camera3D = $CameraPivot/Camera3D
@onready var grab: GrabSlot = $GrabSlot

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _active := false
var _grab_requested := false


func _ready() -> void:
	set_active(false)


func set_active(enabled: bool) -> void:
	_active = enabled
	collision_layer = 1 if enabled else 0
	collision_mask = 1 if enabled else 0
	if not enabled:
		grab.drop()
	visible = enabled
	$HUD.visible = enabled
	set_process(enabled)
	set_physics_process(enabled)
	set_process_unhandled_input(enabled)
	camera.current = enabled
	if enabled:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		camera_pivot.rotation.x = clampf(
			camera_pivot.rotation.x - event.relative.y * mouse_sensitivity,
			deg_to_rad(-pitch_limit_degrees),
			deg_to_rad(pitch_limit_degrees)
		)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = (
			Input.MOUSE_MODE_VISIBLE
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			else Input.MOUSE_MODE_CAPTURED
		)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_grab_requested = not grab.held is WhiteboardTool
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		_grab_requested = true


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = 0.0

	var input_vector := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var local_direction := Vector3(input_vector.x, 0.0, input_vector.y)
	var world_direction := (global_transform.basis * local_direction).normalized()
	var speed := walk_speed
	if Input.is_action_pressed("sprint"):
		speed *= sprint_multiplier

	velocity.x = world_direction.x * speed
	velocity.z = world_direction.z * speed
	move_and_slide()
	var forward := -camera.global_basis.z
	var reach := camera.global_position + forward * 2.2
	var excluded: Array[RID] = [get_rid()]
	if _grab_requested:
		_grab_requested = false
		if is_instance_valid(grab.held):
			var held_tool := grab.held as WhiteboardTool
			var placement := held_tool.placement_point(camera.global_position, reach, excluded) if held_tool else Vector3.INF
			grab.drop(placement)
		elif not grab.press_switch_from_ray(camera.global_position, reach, excluded):
			grab.pick_from_ray(camera.global_position, reach, excluded)
	var tool := grab.held as WhiteboardTool
	if not tool:
		grab.move_held(camera.global_position + forward * 1.0, delta)
		return

	var writing := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var hit := tool.board_hit(camera.global_position, reach, excluded) if writing else {}
	if not writing or hit.is_empty():
		tool.end_stroke()
		tool.aim(forward, delta)
		grab.move_held(camera.global_position + forward * 0.85 - camera.global_basis.y * 0.15, delta)
		return

	var target: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	var direction := -normal if tool.erases else forward
	tool.aim(direction, delta)
	grab.move_held(target - direction * tool.tip_offset + normal * 0.010, delta)
	tool.write_from_tip(excluded)

