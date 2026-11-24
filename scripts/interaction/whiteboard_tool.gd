class_name WhiteboardTool
extends RigidBody3D

@export var erases := false
@export var tip_offset := 0.085
@onready var home_board: Whiteboard = get_parent() as Whiteboard
var _board: Whiteboard
var _dock_pose: Transform3D
var docked := false


func _ready() -> void:
	_dock_pose = transform
	if home_board:
		freeze = true
		docked = true


func aim(direction: Vector3, delta: float = 0.0) -> void:
	if not direction.is_zero_approx():
		var up := Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > 0.98 else Vector3.UP
		var desired := Basis.looking_at(direction, up)
		var weight := 1.0 - exp(-32.0 * delta) if delta > 0.0 else 1.0
		global_basis = global_basis.orthonormalized().slerp(desired, weight)


func try_dock(world_point: Vector3) -> bool:
	if not home_board:
		return false
	var point := home_board.tray.to_local(world_point)
	if absf(point.x) > 0.57 or point.y < -0.12 or point.y > 0.27 or absf(point.z) > 0.27:
		return false

	freeze = true
	transform = _dock_pose
	reset_physics_interpolation()
	docked = true
	return true


func placement_point(from: Vector3, to: Vector3, excluded: Array[RID]) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1, excluded)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if home_board and hit.get("collider") == home_board.tray:
		return hit["position"]
	return Vector3.INF


func contact_direction(hold_point: Vector3, free_direction: Vector3, excluded: Array[RID]) -> Vector3:
	if not erases or not home_board:
		return free_direction
	var normal := home_board.global_basis.z
	var hit := board_hit(hold_point + normal * 0.015, hold_point - normal * (tip_offset + 0.075), excluded)
	if hit.get("collider") == home_board:
		return -normal
	return free_direction


func board_hit(from: Vector3, to: Vector3, excluded: Array[RID]) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 3, excluded)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.get("collider") is Whiteboard:
		return hit
	return {}


func write_from_tip(excluded: Array[RID]) -> void:
	var forward := -global_basis.z
	var tip := global_position + forward * tip_offset
	write_hit(board_hit(tip - forward * 0.020, tip + forward * 0.018, excluded))


func write_hit(hit: Dictionary) -> void:
	var board := hit.get("collider") as Whiteboard
	if board != _board:
		end_stroke()
		_board = board
	if not is_instance_valid(_board):
		return
	# A tool can only write on the front face of the board.
	var normal: Vector3 = hit["normal"]
	if normal.dot(_board.global_basis.z) < 0.9:
		end_stroke()
		return
	_board.mark(get_instance_id(), hit["position"], erases)


func end_stroke() -> void:
	if is_instance_valid(_board):
		_board.end_stroke(get_instance_id())
	_board = null
