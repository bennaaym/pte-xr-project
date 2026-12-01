class_name HandMeshPassthrough
extends Node3D
## Opens live passthrough inside the tracked hand and upper-body proxies.
## The cutout edge uses one of the three PTE boundary treatments.

## Boundary treatments from the PTE edge-rendering study.
enum CutoutMode {
	HARD, ## Binary mask. Sharp, but can alias.
	SOFT, ## Fractional alpha. A smooth gradient between body and room.
	DITHERED, ## Binary stipple whose density follows the soft gradient.
}

signal cutout_mode_changed(mode: CutoutMode)

@export var cutout_mode := CutoutMode.SOFT: set = set_cutout_mode
## Grows the tracked proxies along their normals, in meters. At 0 the cutout never extends
## past the tracked hand and body shapes, and environment depth can only trim them inward.
@export_range(0.0, 0.03, 0.001) var proxy_inflation := 0.0: set = set_proxy_inflation
## The passthrough compositor layer expects premultiplied color.
## Turn off if soft edges show a dark fringe on the headset.
@export var premultiplied_output := true: set = set_premultiplied_output

## Set by XRRuntime while Meta environment depth is running.
var environment_depth_active := false: set = set_environment_depth_active

@onready var _hands: Array[XRNode3D] = [$LeftHand, $RightHand]
@onready var upper_body: UpperBodyMask = $UpperBodyMask
var _enabled := false
var _hdr_overridden := false
var _hdr_restore := false


func _ready() -> void:
	set_enabled(false)
	_apply_cutout_settings()


func set_enabled(enabled: bool) -> void:
	upper_body.set_enabled(enabled)
	_enabled = enabled
	_update_buffer_precision()
	if visible == enabled and is_processing() == enabled:
		return
	visible = enabled
	set_process(enabled)
	if enabled:
		_update_hands()
	else:
		for hand in _hands:
			hand.hide()


func set_cutout_mode(mode: CutoutMode) -> void:
	if cutout_mode == mode:
		return
	cutout_mode = mode
	_apply_cutout_settings()
	cutout_mode_changed.emit(mode)


func set_environment_depth_active(active: bool) -> void:
	environment_depth_active = active
	_apply_cutout_settings()


func set_premultiplied_output(premultiplied: bool) -> void:
	premultiplied_output = premultiplied
	_apply_cutout_settings()


func set_proxy_inflation(inflation: float) -> void:
	proxy_inflation = inflation
	_apply_cutout_settings()


func _apply_cutout_settings() -> void:
	RenderingServer.global_shader_parameter_set(&"PTE_CUTOUT_MODE", int(cutout_mode))
	RenderingServer.global_shader_parameter_set(&"PTE_PROXY_INFLATION", proxy_inflation)
	RenderingServer.global_shader_parameter_set(&"PTE_USE_ENVIRONMENT_DEPTH", environment_depth_active)
	RenderingServer.global_shader_parameter_set(&"PTE_PREMULTIPLIED_OUTPUT", premultiplied_output)
	_update_buffer_precision()


## The Mobile renderer's default 3D buffer stores only 2 bits of alpha, which would band
## soft edges into four steps. Soft mode needs the 16-bit float buffer while it is active.
func _update_buffer_precision() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	var needs_precision := _enabled and cutout_mode == CutoutMode.SOFT
	if needs_precision and not _hdr_overridden:
		_hdr_restore = viewport.use_hdr_2d
		viewport.use_hdr_2d = true
		_hdr_overridden = true
	elif not needs_precision and _hdr_overridden:
		viewport.use_hdr_2d = _hdr_restore
		_hdr_overridden = false


func _process(_delta: float) -> void:
	_update_hands()


func _update_hands() -> void:
	for hand in _hands:
		var skeleton := hand.get_node("HandMesh")
		var mesh := skeleton.call("get_mesh_instance") as MeshInstance3D
		if not mesh:
			hand.hide()
			continue
		if mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tracker := XRServer.get_tracker(hand.tracker) as XRHandTracker
		var tracked := tracker != null and tracker.has_tracking_data and hand.get_has_tracking_data()
		if tracked:
			tracked = tracker.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
			tracked = tracked and bool(tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST) & XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED)
		hand.visible = tracked
