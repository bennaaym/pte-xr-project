class_name RoomLightingController
extends Node3D

signal preset_changed(preset: LightingPreset)

enum LightingPreset {
	NEUTRAL,
	WARM,
	COOL,
}

@export_category("Preset")
@export var preset: LightingPreset = LightingPreset.NEUTRAL

@export_category("Neutral")
@export var neutral_color := Color(1.0, 0.98, 0.94)
@export_range(0.0, 16.0, 0.1) var neutral_key_energy := 1.8
@export_range(0.0, 16.0, 0.1) var neutral_fill_energy := 0.95
@export_range(0.0, 4.0, 0.05) var neutral_ambient_energy := 0.43

@export_category("Warm")
@export var warm_color := Color(1.0, 0.62, 0.34)
@export_range(0.0, 16.0, 0.1) var warm_key_energy := 4.0
@export_range(0.0, 16.0, 0.1) var warm_fill_energy := 1.3
@export_range(0.0, 4.0, 0.05) var warm_ambient_energy := 0.38

@export_category("Cool")
@export var cool_color := Color(0.58, 0.76, 1.0)
@export_range(0.0, 16.0, 0.1) var cool_key_energy := 3.5
@export_range(0.0, 16.0, 0.1) var cool_fill_energy := 2.0
@export_range(0.0, 4.0, 0.05) var cool_ambient_energy := 0.5

@export_category("Scene references")
@export var world_environment_path: NodePath

@onready var key_light: OmniLight3D = $KeyLight
@onready var fill_light: OmniLight3D = $FillLight
@onready var fireplace_light: OmniLight3D = $FireplaceLight
@onready var world_environment: WorldEnvironment = get_node_or_null(world_environment_path)

var _room_lights: Array[OmniLight3D] = []


func _ready() -> void:
	for child in get_children():
		if child is OmniLight3D:
			_room_lights.append(child)
	apply_preset(preset)


func apply_preset(next_preset: LightingPreset) -> void:
	preset = next_preset
	var color: Color
	var key_energy: float
	var fill_energy: float
	var ambient_energy: float

	match preset:
		LightingPreset.WARM:
			color = warm_color
			key_energy = warm_key_energy
			fill_energy = warm_fill_energy
			ambient_energy = warm_ambient_energy
		LightingPreset.COOL:
			color = cool_color
			key_energy = cool_key_energy
			fill_energy = cool_fill_energy
			ambient_energy = cool_ambient_energy
		_:
			color = neutral_color
			key_energy = neutral_key_energy
			fill_energy = neutral_fill_energy
			ambient_energy = neutral_ambient_energy

	key_light.light_color = color
	key_light.light_energy = key_energy
	fill_light.light_color = color.lerp(Color.WHITE, 0.25)
	fill_light.light_energy = fill_energy
	fireplace_light.light_energy = 1.35 if preset == LightingPreset.WARM else 0.9

	if world_environment and world_environment.environment:
		world_environment.environment.ambient_light_color = color
		world_environment.environment.ambient_light_energy = ambient_energy

	print("[Lighting] Applied %s preset" % LightingPreset.keys()[preset])
	preset_changed.emit(preset)


func sample_light_color(point: Vector3) -> Color:
	# Approximate diffuse room color at a world-space point. Use a minimum
	# ambient weight so distant/dim sources don't impose a saturated tint.
	var ambient := world_environment.environment if world_environment else null
	var weight := maxf(0.35, ambient.ambient_light_energy) if ambient else 0.35
	var total := Vector3.ONE * weight
	if ambient:
		var color := ambient.ambient_light_color
		total = Vector3(color.r, color.g, color.b) * weight
	for light in _room_lights:
		if not is_instance_valid(light) or not light.is_visible_in_tree() or light.light_energy <= 0.0:
			continue
		var distance := point.distance_to(light.global_position)
		if distance >= light.omni_range:
			continue
		var range_fade := 1.0 - smoothstep(light.omni_range * 0.5, light.omni_range, distance)
		var contribution := light.light_energy * range_fade / (0.25 + distance * distance)
		var color := light.light_color
		total += Vector3(color.r, color.g, color.b) * contribution
		weight += contribution
	total /= weight
	return Color(total.x, total.y, total.z, 1.0)


func get_lighting_parameters() -> Dictionary:
	return {
		"preset": LightingPreset.keys()[preset],
		"key_color": key_light.light_color,
		"key_energy": key_light.light_energy,
		"fill_color": fill_light.light_color,
		"fill_energy": fill_light.light_energy,
	}

