extends Node3D

@onready var lighting: RoomLightingController = $RoomLighting


func _ready() -> void:
	for child in $VirtualRoom/LightingSwitches.get_children():
		var wall_switch := child as LightingSwitch
		if wall_switch:
			wall_switch.bind(lighting)

