class_name LightingSwitch
extends StaticBody3D

@export var preset: RoomLightingController.LightingPreset
@export var caption := "Neutral"
@onready var rocker: Node3D = $Rocker
@onready var indicator: MeshInstance3D = $Rocker/Indicator
var _lighting: RoomLightingController


func _ready() -> void:
	$Label.text = caption


func bind(lighting: RoomLightingController) -> void:
	_lighting = lighting
	_lighting.preset_changed.connect(_sync)
	_sync(_lighting.preset)


func press() -> bool:
	if not is_instance_valid(_lighting):
		return false
	if _lighting.preset != preset:
		_lighting.apply_preset(preset)
	return true


func _sync(active_preset: RoomLightingController.LightingPreset) -> void:
	var selected := preset == active_preset
	rocker.rotation.x = -0.14 if selected else 0.14
	indicator.visible = selected
