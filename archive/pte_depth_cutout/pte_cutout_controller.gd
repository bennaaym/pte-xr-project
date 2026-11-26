class_name PTECutoutController
extends Node
## Pass-Through Embodiment (PTE) body cutout using per-object depth keying, as in
## Waldow et al. While active, every material under the room is replaced by a
## variant built with PTE_CUTOUT defined (see materials/pte_cutout.gdshaderinc),
## so virtual fragments behind the user's real body are removed and the
## passthrough image of the body shows through. Requires Meta environment depth.

enum CutoutMode { HARD = 1, SOFT = 2, DITHERED = 3, DEPTH_DEBUG = 4, DISTANCE = 5, DISTANCE_RAW = 6 }

const STANDARD_SHADER: Shader = preload("res://materials/pte_standard.gdshader")
const MODE_NAMES := {
	CutoutMode.HARD: "hard",
	CutoutMode.SOFT: "soft",
	CutoutMode.DITHERED: "dithered",
	CutoutMode.DEPTH_DEBUG: "depth debug",
	CutoutMode.DISTANCE: "real distance",
	CutoutMode.DISTANCE_RAW: "real distance, no origin fix",
}

@export var room_path: NodePath
## Radius in metres of the vertical cylinder around the head in which real
## surfaces may cut through. Real objects outside it stay hidden.
@export var body_radius := 0.9
## Real surfaces must be at least this much closer than the virtual one. This
## plays the role of the paper's slightly raised virtual floor.
@export var depth_bias := 0.05
@export var edge_softness := 0.04
## Dithered-cutout remap parameters c and s from the paper.
@export var dither_cutoff := 0.47
@export var dither_spread := 0.35

var mode := CutoutMode.DITHERED
var _active := false
# Each entry: [GeometryInstance3D, surface index or -1 for material_override, original slot value]
var _replaced: Array[Array] = []
var _variants: Dictionary[String, Material] = {}
var _shaders: Dictionary[String, Shader] = {}
var _unsupported_reported: Dictionary[String, bool] = {}


func _ready() -> void:
	# The PTE_* globals are declared in project.godot [shader_globals].
	RenderingServer.global_shader_parameter_set(&"PTE_CUTOUT_MODE", 0)
	RenderingServer.global_shader_parameter_set(&"PTE_BODY_RADIUS", body_radius)
	RenderingServer.global_shader_parameter_set(&"PTE_DEPTH_BIAS", depth_bias)
	RenderingServer.global_shader_parameter_set(&"PTE_EDGE_SOFTNESS", edge_softness)
	RenderingServer.global_shader_parameter_set(&"PTE_DITHER_CUTOFF", dither_cutoff)
	RenderingServer.global_shader_parameter_set(&"PTE_DITHER_SPREAD", dither_spread)


func _process(_delta: float) -> void:
	if not _active:
		return
	# The XR origin moves with locomotion; see PTE_WORLD_ORIGIN in pte_cutout.gdshaderinc.
	var origin := XRServer.world_origin
	RenderingServer.global_shader_parameter_set(&"PTE_WORLD_ORIGIN", Projection(origin))
	RenderingServer.global_shader_parameter_set(&"PTE_WORLD_ORIGIN_INV", Projection(origin.affine_inverse()))


func is_active() -> bool:
	return _active


func get_mode_name() -> String:
	return MODE_NAMES[mode]


## Callers must only activate this after Meta environment depth has started;
## the PTE shaders reference the plugin's META_ENVIRONMENT_DEPTH_* globals.
func set_active(enabled: bool) -> void:
	if enabled == _active:
		return
	_active = enabled
	if enabled:
		_replace_room_materials()
	else:
		_restore_room_materials()
	RenderingServer.global_shader_parameter_set(&"PTE_CUTOUT_MODE", int(mode) if enabled else 0)
	print("[PTE] Body cutout %s (%s edge); XR world origin %s" % ["on" if enabled else "off", get_mode_name(), XRServer.world_origin.origin])


func cycle_mode() -> void:
	var order := [CutoutMode.DITHERED, CutoutMode.SOFT, CutoutMode.HARD, CutoutMode.DEPTH_DEBUG, CutoutMode.DISTANCE, CutoutMode.DISTANCE_RAW]
	set_mode(order[(order.find(mode) + 1) % order.size()])


func set_mode(next_mode: CutoutMode) -> void:
	var soft_changed := (mode == CutoutMode.SOFT) != (next_mode == CutoutMode.SOFT)
	mode = next_mode
	if not _active:
		return
	# Soft cutouts need alpha-blended variants; hard and dithered ones stay opaque.
	if soft_changed:
		_restore_room_materials()
		_replace_room_materials()
	RenderingServer.global_shader_parameter_set(&"PTE_CUTOUT_MODE", int(mode))
	print("[PTE] Cutout edge: %s" % get_mode_name())


func _replace_room_materials() -> void:
	var room := get_node(room_path)
	for node in room.find_children("*", "GeometryInstance3D", true, false):
		var geometry := node as GeometryInstance3D
		if geometry.material_override:
			_replace_slot(geometry, -1, geometry.material_override)
			continue
		var mesh_instance := geometry as MeshInstance3D
		if mesh_instance and mesh_instance.mesh:
			for surface in mesh_instance.get_surface_override_material_count():
				_replace_slot(geometry, surface, mesh_instance.get_active_material(surface))


func _restore_room_materials() -> void:
	for entry in _replaced:
		var geometry := entry[0] as GeometryInstance3D
		if not is_instance_valid(geometry):
			continue
		if entry[1] == -1:
			geometry.material_override = entry[2]
		else:
			(geometry as MeshInstance3D).set_surface_override_material(entry[1], entry[2])
	_replaced.clear()


func _replace_slot(geometry: GeometryInstance3D, surface: int, source: Material) -> void:
	var variant := _variant_for(source)
	if not variant:
		return
	if surface == -1:
		_replaced.append([geometry, -1, geometry.material_override])
		geometry.material_override = variant
	else:
		var mesh_instance := geometry as MeshInstance3D
		_replaced.append([geometry, surface, mesh_instance.get_surface_override_material(surface)])
		mesh_instance.set_surface_override_material(surface, variant)


func _variant_for(source: Material) -> Material:
	if not source:
		return null
	var soft := mode == CutoutMode.SOFT
	var key := "%d:%s" % [source.get_instance_id(), soft]
	if _variants.has(key):
		return _variants[key]

	var variant: ShaderMaterial
	if source is StandardMaterial3D:
		variant = _standard_variant(source, soft)
	elif source is ShaderMaterial and source.shader and source.shader.code.contains("PTE_FRAGMENT_BEGIN"):
		var shader_source := source as ShaderMaterial
		variant = ShaderMaterial.new()
		variant.shader = _cutout_shader(shader_source.shader.code, shader_source.shader.resource_path, soft, false)
		for uniform in shader_source.shader.get_shader_uniform_list():
			variant.set_shader_parameter(uniform.name, shader_source.get_shader_parameter(uniform.name))
	else:
		var label := source.resource_path if source.resource_path else source.get_class()
		if not _unsupported_reported.has(label):
			_unsupported_reported[label] = true
			push_warning("[PTE] %s has no cutout variant; it will hide the body" % label)
		return null

	variant.render_priority = source.render_priority
	_variants[key] = variant
	return variant


func _standard_variant(source: StandardMaterial3D, soft: bool) -> ShaderMaterial:
	var unshaded := source.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
	var variant := ShaderMaterial.new()
	variant.shader = _cutout_shader(STANDARD_SHADER.code, STANDARD_SHADER.resource_path, soft, unshaded)
	variant.set_shader_parameter(&"albedo", source.albedo_color)
	variant.set_shader_parameter(&"use_albedo_texture", source.albedo_texture != null)
	if source.albedo_texture:
		variant.set_shader_parameter(&"texture_albedo", source.albedo_texture)
	variant.set_shader_parameter(&"roughness", source.roughness)
	variant.set_shader_parameter(&"metallic", source.metallic)
	variant.set_shader_parameter(&"specular", source.metallic_specular)
	if source.emission_enabled:
		variant.set_shader_parameter(&"emission", source.emission)
		variant.set_shader_parameter(&"emission_energy", source.emission_energy_multiplier)
	return variant


func _cutout_shader(code: String, path: String, soft: bool, unshaded: bool) -> Shader:
	var key := "%s:%s:%s" % [path, soft, unshaded]
	if _shaders.has(key):
		return _shaders[key]
	var defines := "#define PTE_CUTOUT\n"
	if soft:
		defines += "#define PTE_SOFT\n"
	if unshaded:
		defines += "#define PTE_UNSHADED\n"
	var line_end := code.find("\n", code.find("shader_type")) + 1
	var shader := Shader.new()
	shader.code = code.substr(0, line_end) + defines + code.substr(line_end)
	_shaders[key] = shader
	return shader

