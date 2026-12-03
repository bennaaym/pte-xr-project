class_name PassthroughColorController
extends Node
## Estimates room color around the tracked hands and styles the Quest underlay.
## Reuses two RGB tables; the cutout shaders still decide where video is visible.

const LUT_RESOLUTION := 16
const FILTER_DISABLED := 0
const LIGHT_SAMPLE_INTERVAL := 0.10
const STYLE_UPDATE_INTERVAL := 1.0 / 30.0
const STYLE_EPSILON := 0.008
const NEUTRAL_BAND := 0.06
const LUT_LUMA_WEIGHTS := Vector3(0.2126, 0.7152, 0.0722)
const VIEW_EDGE_START := 0.65
const MIN_SAMPLE_DEPTH_METERS := 0.25
const HAND_TRACKERS := [&"/user/hand_tracker/left", &"/user/hand_tracker/right"]
const SAMPLE_JOINTS: Array[XRHandTracker.HandJoint] = [
	XRHandTracker.HAND_JOINT_PALM,
	XRHandTracker.HAND_JOINT_WRIST,
	XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL,
	XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL,
	XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL,
]
const REQUIRED_METHODS := [
	&"is_passthrough_started", &"has_color_passthrough_capability",
	&"get_max_color_lut_resolution", &"set_color_lut", &"set_passthrough_filter",
]

@export var lighting_path: NodePath = ^"../RoomLighting"
@export var enabled := true:
	set(value):
		enabled = value
		if is_node_ready():
			_refresh_target()
@export_range(0.0, 1.0, 0.05) var tint_strength := 0.65
@export_range(0.0, 2.0, 0.05) var transition_seconds := 0.35
@export_range(0.0, 1.0, 0.05) var local_influence := 0.65
## Minimum tint in the selected preset's direction before applying tint strength.
@export_range(0.0, 1.0, 0.05) var preset_tint_floor := 0.10

var _lighting: RoomLightingController
var _extension: Object
var _origin: XROrigin3D
var _camera: XRCamera3D
var _warm_lut: RefCounted
var _cool_lut: RefCounted
var _target_tint := 0.0
var _visible_tint := 0.0
var _sent_tint := INF
var _sample_elapsed := 0.0
var _style_elapsed := 0.0


func _ready() -> void:
	set_process(false)
	_lighting = get_node_or_null(lighting_path) as RoomLightingController
	if _lighting:
		_lighting.preset_changed.connect(_on_preset_changed)
		_refresh_target()


func _exit_tree() -> void:
	end_session()


func begin_session(extension: Object, origin: XROrigin3D = null, camera: XRCamera3D = null) -> bool:
	end_session()
	if not _lighting or not is_instance_valid(extension):
		return false
	for method: StringName in REQUIRED_METHODS:
		if not extension.has_method(method):
			return false
	if not extension.call("is_passthrough_started") or not extension.call("has_color_passthrough_capability"):
		return false
	var maximum: int = extension.call("get_max_color_lut_resolution")
	if maximum < 2 or not ClassDB.class_exists("OpenXRMetaPassthroughColorLut"):
		push_warning("[PTE Color] Color LUTs unavailable; keeping natural passthrough.")
		return false
	var resolution := LUT_RESOLUTION
	while resolution > maximum:
		resolution >>= 1
	# These two tables stay resident for the session. The runtime blends each
	# with the unmodified camera image using the weight in set_color_lut.
	_warm_lut = _create_lut(make_lut_image(_lighting.warm_color.clamp(), resolution))
	_cool_lut = _create_lut(make_lut_image(_lighting.cool_color.clamp(), resolution))
	if _warm_lut == null or _cool_lut == null:
		end_session()
		push_warning("[PTE Color] LUT creation failed; keeping natural passthrough.")
		return false
	_extension = extension
	_origin = origin
	_camera = camera
	_refresh_target()
	set_process(true)
	print("[PTE Color] Adaptive passthrough lighting ready.")
	return true


func end_session() -> void:
	set_process(false)
	if is_instance_valid(_extension):
		_extension.call("set_passthrough_filter", FILTER_DISABLED)
	_extension = null
	_origin = null
	_camera = null
	_warm_lut = null
	_cool_lut = null
	_visible_tint = 0.0
	_sent_tint = INF
	_sample_elapsed = 0.0
	_style_elapsed = 0.0


static func make_lut_image(gain: Color, resolution: int = LUT_RESOLUTION) -> Image:
	# Vendor 5.1.0 accepts a strip of blue slices; red changes across a slice
	# and green changes down it.
	var image := Image.create_empty(resolution * resolution, resolution, false, Image.FORMAT_RGB8)
	var denominator := float(resolution - 1)
	var gain_rgb := Vector3(gain.r, gain.g, gain.b)
	for blue in range(resolution):
		for green in range(resolution):
			for red in range(resolution):
				var rgb := Vector3(red, green, blue) / denominator
				var luma := rgb.dot(LUT_LUMA_WEIGHTS)
				# Fade toward the input color near black and white.
				var midtone_weight := 4.0 * luma * (1.0 - luma)
				var mapped := rgb.lerp(rgb * gain_rgb, midtone_weight)
				image.set_pixel(blue * resolution + red, green, Color(mapped.x, mapped.y, mapped.z))
	return image


func _on_preset_changed(_preset: RoomLightingController.LightingPreset) -> void:
	_refresh_target()


func _refresh_target() -> void:
	if not _lighting or not enabled:
		_target_tint = 0.0
		return
	var preset_tint := 0.0
	match _lighting.preset:
		RoomLightingController.LightingPreset.WARM:
			preset_tint = 1.0
		RoomLightingController.LightingPreset.COOL:
			preset_tint = -1.0
	var local_tint := _sample_room_tint(preset_tint)
	var mixed := lerpf(preset_tint, local_tint, local_influence)
	# Keep the selected wall preset recognizable even beside an opposing light.
	if preset_tint > 0.0:
		mixed = maxf(mixed, preset_tint_floor)
	elif preset_tint < 0.0:
		mixed = minf(mixed, -preset_tint_floor)
	_target_tint = clampf(mixed * tint_strength, -1.0, 1.0)


func _sample_room_tint(fallback: float) -> float:
	if not is_instance_valid(_camera) or not is_instance_valid(_origin):
		return fallback
	var view_size := _camera.get_viewport().get_visible_rect().size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return fallback
	var world_to_view := _camera.get_camera_transform().affine_inverse()
	var min_depth := MIN_SAMPLE_DEPTH_METERS * XRServer.world_scale
	var weighted_tint := 0.0
	var total_weight := 0.0
	for tracker_name: StringName in HAND_TRACKERS:
		var points := _tracked_hand_points(tracker_name)
		for point in points:
			var depth := -(world_to_view * point).z
			if depth <= _camera.near:
				continue
			var screen := (_camera.unproject_position(point) / view_size * 2.0 - Vector2.ONE).abs()
			var visibility := 1.0 - smoothstep(VIEW_EDGE_START, 1.0, maxf(screen.x, screen.y))
			if visibility <= 0.0:
				continue
			# Approximate projected area using depth and soften the field-of-view edge.
			# Normalize per hand so more tracked joints alone do not add influence.
			var distance := maxf(depth, min_depth)
			var weight := visibility / (distance * distance * points.size())
			weighted_tint += _light_temperature(_lighting.sample_light_color(point)) * weight
			total_weight += weight
	if total_weight > 0.0:
		return weighted_tint / total_weight
	# With no visible samples, estimate light in the expected hand area.
	var point := _camera.to_global(Vector3(0.0, -0.25, -0.35) * XRServer.world_scale)
	return _light_temperature(_lighting.sample_light_color(point))


func _tracked_hand_points(tracker_name: StringName) -> PackedVector3Array:
	var points := PackedVector3Array()
	var hand := XRServer.get_tracker(tracker_name) as XRHandTracker
	if not hand or not hand.has_tracking_data or hand.hand_tracking_source != XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED:
		return points
	var reference_frame := XRServer.get_reference_frame()
	var world_scale := XRServer.world_scale
	for joint in SAMPLE_JOINTS:
		if hand.get_hand_joint_flags(joint) & XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED:
			var position := hand.get_hand_joint_transform(joint).origin
			if position.is_finite():
				points.append(_origin.to_global(reference_frame * (position * world_scale)))
	return points


func _light_temperature(color: Color) -> float:
	var difference := color.r - color.b
	var anchor := absf(_lighting.warm_color.r - _lighting.warm_color.b) if difference >= 0.0 else absf(_lighting.cool_color.r - _lighting.cool_color.b)
	return signf(difference) * clampf((absf(difference) - NEUTRAL_BAND) / maxf(anchor - NEUTRAL_BAND, 0.01), 0.0, 1.0)


func _process(delta: float) -> void:
	if not is_instance_valid(_extension):
		end_session()
		return
	_sample_elapsed += delta
	if _sample_elapsed >= LIGHT_SAMPLE_INTERVAL:
		_sample_elapsed = 0.0
		_refresh_target()
	_style_elapsed += delta
	if _style_elapsed < STYLE_UPDATE_INTERVAL:
		return
	var elapsed := _style_elapsed
	_style_elapsed = 0.0
	if not _extension.call("is_passthrough_started"):
		_sent_tint = INF # Reapply after a transient pause.
		return
	var blend := 1.0 if transition_seconds <= 0.0 else 1.0 - exp(-3.0 * elapsed / transition_seconds)
	_visible_tint = lerpf(_visible_tint, _target_tint, blend)
	if absf(_visible_tint - _target_tint) < STYLE_EPSILON:
		_visible_tint = _target_tint
	var next := 0.0 if absf(_visible_tint) < STYLE_EPSILON else _visible_tint
	if is_zero_approx(next):
		if _sent_tint != 0.0:
			_extension.call("set_passthrough_filter", FILTER_DISABLED)
			_sent_tint = 0.0
	elif absf(next - _sent_tint) >= STYLE_EPSILON:
		_extension.call("set_color_lut", absf(next), _warm_lut if next > 0.0 else _cool_lut)
		_sent_tint = next


func _create_lut(image: Image) -> RefCounted:
	return OpenXRMetaPassthroughColorLut.create_from_image(
		image, OpenXRMetaPassthroughColorLut.COLOR_LUT_CHANNELS_RGB)
