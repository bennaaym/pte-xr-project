extends Node3D

@onready var lighting: RoomLightingController = $RoomLighting
@onready var passthrough: HandMeshPassthrough = $XRPlayer/XROrigin3D/HandMeshPassthrough


func _ready() -> void:
	passthrough.bind_lighting_panel($VirtualRoom/LightingSwitches)
	for child in $VirtualRoom/LightingSwitches.get_children():
		var wall_switch := child as LightingSwitch
		if wall_switch:
			wall_switch.bind(lighting)

	for child in $VirtualRoom/CutoutModeSwitches.get_children():
		var mode_switch := child as CutoutModeSwitch
		if mode_switch:
			mode_switch.bind(passthrough)

	var runtime: XRRuntime = $XRRuntime
	$DesktopStatus.visible = not get_viewport().use_xr
	runtime.mode_changed.connect(_show_mode)
	_show_mode(runtime.active_mode, runtime.mode_status)


func _show_mode(_mode: XRRuntime.Mode, status: String) -> void:
	$DesktopStatus/Mode.text = status
	$XRPlayer/XROrigin3D/XRCamera3D/ModeStatus.text = status
