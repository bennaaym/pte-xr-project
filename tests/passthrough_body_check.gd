extends SceneTree
## Desktop check for PassthroughBody proxy placement (no XR runtime needed).
## Run: godot --headless --path . -s tests/passthrough_body_check.gd

const Body := preload("res://scripts/xr/passthrough_body.gd")


func _initialize() -> void:
	var ok := true
	var origin := XROrigin3D.new()
	var camera := XRCamera3D.new()
	camera.name = "XRCamera3D"
	camera.position = Vector3(0, 1.6, 0)
	origin.add_child(camera)
	var body: Body = Body.new()
	body.name = "PassthroughBody"
	origin.add_child(body)
	root.add_child(origin)
	await process_frame
	print("[BodyCheck] geometry class available: %s" % Body.is_supported())
	body.parts = Body.Parts.UPPER_BODY
	body.set_active(true)
	var torso := body.get_node_or_null("torso") as Node3D
	ok = ok and torso != null and torso.get_class() == "OpenXRFbPassthroughGeometry" and torso.visible
	ok = ok and torso.get(&"enable_hole_punch") == true and torso.get(&"mesh") is BoxMesh
	# Arm IK: wrist in reach must give segment lengths equal to the bone lengths.
	var used: Dictionary[String, bool] = {}
	var shoulder := Vector3(0.18, 1.36, 0.06)
	var wrist := Vector3(0.25, 1.1, -0.35)
	body._update_arm("right", shoulder, wrist, Basis(), 1.0, used)
	var upper := body.get_node("right_upper_arm") as Node3D
	var fore := body.get_node("right_forearm") as Node3D
	var elbow := upper.position * 2.0 - shoulder
	ok = ok and absf(shoulder.distance_to(elbow) - body.upper_arm_length) < 0.001
	ok = ok and absf(elbow.distance_to(wrist) - body.forearm_length) < 0.001
	ok = ok and fore.position.is_equal_approx((elbow + wrist) * 0.5)
	ok = ok and elbow.y < (shoulder.y + wrist.y) * 0.5 and elbow.x > shoulder.x - 0.01
	body.set_active(false)
	await process_frame
	ok = ok and body.get_child_count() == 0
	print("[BodyCheck] %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
