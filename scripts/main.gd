extends Node3D

@onready var lighting: RoomLightingController = $RoomLighting
@onready var passthrough: HandMeshPassthrough = $XRPlayer/XROrigin3D/HandMeshPassthrough


func _ready() -> void:
	for child in $VirtualRoom/LightingSwitches.get_children():
		var wall_switch := child as LightingSwitch
		if wall_switch:
			wall_switch.bind(lighting)

	for child in $VirtualRoom/CutoutModeSwitches.get_children():
		var mode_switch := child as CutoutModeSwitch
		if mode_switch:
			mode_switch.bind(passthrough)
