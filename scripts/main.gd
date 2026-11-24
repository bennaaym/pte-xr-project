extends Node3D

@onready var lighting: Node = $RoomLighting


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return

	match event.keycode:
		KEY_1:
			lighting.call("apply_preset", 0)
		KEY_2:
			lighting.call("apply_preset", 1)
		KEY_3:
			lighting.call("apply_preset", 2)

