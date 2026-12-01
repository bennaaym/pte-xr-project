class_name LightingSwitch
extends PanelSwitch

@export var preset: RoomLightingController.LightingPreset
var _lighting: RoomLightingController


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
	set_selected(preset == active_preset)
