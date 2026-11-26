extends SceneTree

const PTECutout := preload("res://scripts/xr/pte_cutout_controller.gd")
## Manual GPU check for the PTE cutout shaders. Headless runs do not compile
## shaders, so run this with a window and look for "SHADER ERROR" in the output:
##   godot --path . --rendering-method mobile -s tests/pte_shader_compile_check.gd

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await process_frame
	var pte: PTECutout = main.get_node("PTECutout")
	pte.set_active(true)
	print("[PTECheck] replaced slots: ", pte._replaced.size())
	for i in 10: await process_frame
	pte.set_mode(PTECutout.CutoutMode.SOFT)
	print("[PTECheck] soft slots: ", pte._replaced.size())
	for i in 10: await process_frame
	pte.set_mode(PTECutout.CutoutMode.HARD)
	for i in 10: await process_frame
	pte.set_mode(PTECutout.CutoutMode.DEPTH_DEBUG)
	for i in 10: await process_frame
	pte.set_active(false)
	for i in 5: await process_frame
	var leftover := 0
	for n in main.get_node("VirtualRoom").find_children("*", "MeshInstance3D", true, false):
		for s in (n as MeshInstance3D).get_surface_override_material_count():
			var m: Material = n.get_surface_override_material(s)
			if m is ShaderMaterial and (m as ShaderMaterial).shader.code.contains("#define PTE_CUTOUT"):
				leftover += 1
	print("[PTECheck] leftover PTE materials after restore: ", leftover)
	print("[PTECheck] %s - inspect the log for SHADER ERROR lines" % ("PASS" if leftover == 0 else "FAIL"))
	quit()
