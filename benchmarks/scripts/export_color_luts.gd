extends SceneTree

func _initialize() -> void:
	var output := OS.get_environment("PTE_BENCHMARK_RESULTS")
	if output.is_empty() or not DirAccess.dir_exists_absolute(output):
		push_error("Set PTE_BENCHMARK_RESULTS to an existing absolute output directory.")
		quit(1)
		return
	output = output.trim_suffix("/") + "/"
	var controller = load("res://scripts/xr/passthrough_color_controller.gd")
	var lighting = load("res://scenes/lighting/RoomLighting.tscn").instantiate()
	var parameters := {"resolution": 16, "blend": 0.65, "warm_srgb": [lighting.warm_color.r, lighting.warm_color.g, lighting.warm_color.b], "cool_srgb": [lighting.cool_color.r, lighting.cool_color.g, lighting.cool_color.b]}
	controller.make_lut_image(lighting.warm_color, 16).save_png(output + "warm-lut.png")
	controller.make_lut_image(lighting.cool_color, 16).save_png(output + "cool-lut.png")
	FileAccess.open(output + "color-model-parameters.json", FileAccess.WRITE).store_string(JSON.stringify(parameters, "  "))
	lighting.free()
	print("Exported original source LUTs; no scene or source changes.")
	quit()
