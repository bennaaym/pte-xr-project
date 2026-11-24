extends SceneTree

const SCENES := [
	"res://scenes/Main.tscn",
	"res://scenes/players/XRPlayer.tscn",
	"res://scenes/players/DesktopPlayer.tscn",
	"res://scenes/room/VirtualRoom.tscn",
	"res://scenes/room/components/RoomShell.tscn",
	"res://scenes/room/components/Table.tscn",
	"res://scenes/room/components/CoffeeTable.tscn",
	"res://scenes/room/components/Bookshelf.tscn",
	"res://scenes/room/components/Chair.tscn",
	"res://scenes/room/components/Fireplace.tscn",
	"res://scenes/room/components/Book.tscn",
]

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for scene_path in SCENES:
		var packed_scene := load(scene_path) as PackedScene
		_check(packed_scene != null, "Could not load %s" % scene_path)
		if packed_scene:
			var instance := packed_scene.instantiate()
			_check(instance != null, "Could not instantiate %s" % scene_path)
			if instance:
				instance.free()

	var main_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := main_scene.instantiate()
	root.add_child(main)
	await process_frame

	_check(main.get_node_or_null("VirtualRoom") != null, "Main is missing VirtualRoom")
	_check(main.get_node_or_null("XRPlayer") != null, "Main is missing XRPlayer")
	_check(main.get_node_or_null("DesktopPlayer") != null, "Main is missing DesktopPlayer")
	_check(main.get_node_or_null("RoomLighting") != null, "Main is missing RoomLighting")
	_check(main.get_node("XRPlayer").visible == false, "XRPlayer should be disabled in headless fallback")
	_check(main.get_node("DesktopPlayer").visible == true, "DesktopPlayer should be active in headless fallback")

	var floor_mesh := main.get_node("VirtualRoom/RoomShell/Floor/Mesh") as MeshInstance3D
	var floor_box := floor_mesh.mesh as BoxMesh
	_check(floor_box.size.is_equal_approx(Vector3(6.4, 0.1, 6.8)), "Room floor must be 6.4 m by 6.8 m")
	var back_wall_mesh := main.get_node("VirtualRoom/RoomShell/BackWall/Mesh") as MeshInstance3D
	var wall_box := back_wall_mesh.mesh as BoxMesh
	_check(is_equal_approx(wall_box.size.y, 2.9), "Room wall must be 2.9 m high")

	var player := main.get_node("DesktopPlayer") as CharacterBody3D
	var grab := player.get_node("GrabSlot") as GrabSlot
	var book := main.get_node("VirtualRoom/TableBook02") as RigidBody3D
	await physics_frame
	await physics_frame
	var aim := book.global_position
	_check(grab.pick_from_ray(aim + Vector3.UP * 0.35, aim, [player.get_rid()]), "Ray must pick up the upper book")
	_check(book.freeze and grab.held == book, "Picked-up book should be held and frozen")
	var original_height := book.global_position.y
	for step in range(12):
		await physics_frame
		grab.move_held(aim + Vector3.UP * 0.5, 1.0 / 60.0)
	_check(book.global_position.y > original_height + 0.3, "Held book should move with the grab target")
	grab.drop()
	_check(not book.freeze and book.collision_layer == 2, "Dropping must restore physics and collision")
	var dropped_height := book.global_position.y
	for step in range(20):
		await physics_frame
	_check(book.global_position.y < dropped_height - 0.1, "Dropped book should fall under gravity")

	var left_grab := main.get_node("XRPlayer/XROrigin3D/LeftGrab") as GrabSlot
	var right_grab := main.get_node("XRPlayer/XROrigin3D/RightGrab") as GrabSlot
	_check(left_grab.pick_near(book.global_position, 0.06), "A near-hand query should pick up the book")
	_check(not right_grab.try_pick(left_grab.held), "Both hands must not hold the same prop")
	left_grab.drop()

	var start_position := player.global_position
	Input.action_press("move_left")
	for step in range(15):
		await physics_frame
	Input.action_release("move_left")
	_check(player.global_position.x < start_position.x - 0.3, "Desktop movement should change position")

	var lighting := main.get_node("RoomLighting")
	lighting.call("apply_preset", 1)
	var warm_parameters: Dictionary = lighting.call("get_lighting_parameters")
	_check(warm_parameters["preset"] == "WARM", "Warm lighting preset did not apply")
	lighting.call("apply_preset", 2)
	var cool_parameters: Dictionary = lighting.call("get_lighting_parameters")
	_check(cool_parameters["preset"] == "COOL", "Cool lighting preset did not apply")

	main.free()
	if _failures.is_empty():
		print("[SmokeTest] PASS - scenes, scale, lighting, desktop movement and grab physics")
		quit(0)
	else:
		for failure in _failures:
			push_error("[SmokeTest] %s" % failure)
		quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)

