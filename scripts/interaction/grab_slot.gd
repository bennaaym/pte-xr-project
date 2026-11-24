class_name GrabSlot
extends Node3D

const PROP_LAYER := 2
const SWITCH_LAYER := 4
var held: RigidBody3D


func press_switch_from_ray(from: Vector3, to: Vector3, excluded: Array[RID]) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1 | PROP_LAYER | SWITCH_LAYER, excluded)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var wall_switch := hit.get("collider") as LightingSwitch
	return wall_switch != null and wall_switch.press()


func press_switch_near(point: Vector3) -> bool:
	var sphere := SphereShape3D.new()
	sphere.radius = 0.045
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform.origin = point
	query.collision_mask = SWITCH_LAYER
	var hits := get_world_3d().direct_space_state.intersect_shape(query, 1)
	if hits.is_empty():
		return false
	var wall_switch := hits[0].get("collider") as LightingSwitch
	return wall_switch != null and wall_switch.press()


func pick_from_ray(from: Vector3, to: Vector3, excluded: Array[RID]) -> bool:
	if is_instance_valid(held):
		return false
	var ray := PhysicsRayQueryParameters3D.create(from, to, 3, excluded)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return try_pick(hit.get("collider") as RigidBody3D)


func pick_near(point: Vector3, radius: float) -> bool:
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform.origin = point
	query.collision_mask = PROP_LAYER
	var closest: RigidBody3D
	var best_distance := INF
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 12):
		var candidate := hit.get("collider") as RigidBody3D
		if _can_pick(candidate):
			var distance := point.distance_squared_to(candidate.global_position)
			if distance < best_distance:
				best_distance = distance
				closest = candidate
	return try_pick(closest)


func try_pick(body: RigidBody3D) -> bool:
	if is_instance_valid(held) or not _can_pick(body):
		return false
	held = body
	if held is WhiteboardTool:
		held.docked = false
	held.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	held.freeze = true
	# Keep the carrying body out of the other hand's selection queries.
	held.collision_layer = 0
	return true


func _can_pick(body: RigidBody3D) -> bool:
	return is_instance_valid(body) and body.is_in_group("pickup") and (
		not body.freeze or (body is WhiteboardTool and body.docked)
	)


func move_held(target: Vector3, delta: float) -> void:
	if not is_instance_valid(held):
		return
	var motion := target - held.global_position
	if held is WhiteboardTool:
		motion *= 1.0 - exp(-26.0 * delta)
	motion = motion.limit_length(5.0 * delta)
	if motion.is_zero_approx():
		return
	var collision := KinematicCollision3D.new()
	if held.test_move(held.global_transform, motion, collision, 0.003):
		motion = collision.get_travel()
	held.global_position += motion


func drop(placement: Vector3 = Vector3.INF) -> void:
	if is_instance_valid(held):
		held.collision_layer = PROP_LAYER
		held.linear_velocity = Vector3.ZERO
		held.angular_velocity = Vector3.ZERO
		var tool := held as WhiteboardTool
		if tool:
			tool.end_stroke()
			var point := placement if placement.is_finite() else tool.global_position
			if tool.try_dock(point):
				held = null
				return
		held.freeze = false
		held.sleeping = false
	held = null
