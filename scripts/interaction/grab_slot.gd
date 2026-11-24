class_name GrabSlot
extends Node3D

const PROP_LAYER := 2
var held: RigidBody3D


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
		if candidate and candidate.is_in_group("pickup") and not candidate.freeze:
			var distance := point.distance_squared_to(candidate.global_position)
			if distance < best_distance:
				best_distance = distance
				closest = candidate
	return try_pick(closest)


func try_pick(body: RigidBody3D) -> bool:
	if is_instance_valid(held) or not body or body.freeze or not body.is_in_group("pickup"):
		return false
	held = body
	held.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	held.freeze = true
	# Keep the carrying body out of the other hand's selection queries.
	held.collision_layer = 0
	return true


func move_held(target: Vector3, delta: float) -> void:
	if not is_instance_valid(held):
		return
	var motion := (target - held.global_position).limit_length(5.0 * delta)
	if motion.is_zero_approx():
		return
	var collision := KinematicCollision3D.new()
	if held.test_move(held.global_transform, motion, collision, 0.003):
		motion = collision.get_travel()
	held.global_position += motion


func drop() -> void:
	if is_instance_valid(held):
		held.collision_layer = PROP_LAYER
		held.linear_velocity = Vector3.ZERO
		held.angular_velocity = Vector3.ZERO
		held.freeze = false
		held.sleeping = false
	held = null
