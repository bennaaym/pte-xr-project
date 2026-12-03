class_name CutoutModeSwitch
extends PanelSwitch
## Selects how the boundary between the real body and the virtual room is drawn.

@export var mode: HandMeshPassthrough.CutoutMode
var _passthrough: HandMeshPassthrough


func bind(passthrough: HandMeshPassthrough) -> void:
	_passthrough = passthrough
	_passthrough.cutout_mode_changed.connect(_sync)
	_sync(_passthrough.cutout_mode)


func press() -> bool:
	if not is_instance_valid(_passthrough):
		return false
	_passthrough.cutout_mode = mode
	return true


func _sync(active_mode: HandMeshPassthrough.CutoutMode) -> void:
	set_selected(mode == active_mode)
