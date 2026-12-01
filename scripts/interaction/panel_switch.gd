class_name PanelSwitch
extends StaticBody3D
## Rocker switch shell shared by wall panels. Subclasses decide what a press does.

@export var caption := ""
@onready var rocker: Node3D = $Rocker
@onready var indicator: MeshInstance3D = $Rocker/Indicator


func _ready() -> void:
	$Label.text = caption


## Returns true when the press was handled.
func press() -> bool:
	return false


func set_selected(selected: bool) -> void:
	rocker.rotation.x = -0.14 if selected else 0.14
	indicator.visible = selected
