class_name Whiteboard
extends StaticBody3D

const CANVAS_SIZE := Vector2i(768, 440)
const BACKGROUND := Color("#f2f3ef")
const INK := Color("#244971")

@onready var surface: MeshInstance3D = $WritingSurface
@onready var tray: StaticBody3D = $Tray
var canvas: Image
var _texture: ImageTexture
var _last_point: Dictionary[int, Vector2] = {}


func _ready() -> void:
	canvas = Image.create_empty(CANVAS_SIZE.x, CANVAS_SIZE.y, false, Image.FORMAT_RGB8)
	canvas.fill(BACKGROUND)
	_texture = ImageTexture.create_from_image(canvas)
	var material := StandardMaterial3D.new()
	material.albedo_texture = _texture
	material.roughness = 0.85
	surface.material_override = material


func mark(tool_id: int, world_point: Vector3, erase: bool) -> bool:
	var point := surface.to_local(world_point)
	var size := (surface.mesh as QuadMesh).size
	var uv := Vector2(point.x / size.x + 0.5, 0.5 - point.y / size.y)
	if uv.x < 0.0 or uv.y < 0.0 or uv.x >= 1.0 or uv.y >= 1.0:
		end_stroke(tool_id)
		return false

	var pixel := uv * Vector2(CANVAS_SIZE)
	var previous := _last_point.get(tool_id, pixel) as Vector2
	var distance := previous.distance_to(pixel)
	if tool_id in _last_point and distance < 0.7:
		return true
	# A large tracking jump begins a new stroke.
	if distance > 100.0:
		previous = pixel
		distance = 0.0
	var steps := maxi(1, ceili(distance / 2.0))
	for step in range(steps + 1):
		_stamp(Vector2i(previous.lerp(pixel, float(step) / steps)), Vector2i(21, 14) if erase else Vector2i(2, 2), BACKGROUND if erase else INK)
	_last_point[tool_id] = pixel
	_texture.update(canvas)
	return true


func end_stroke(tool_id: int) -> void:
	_last_point.erase(tool_id)


func _stamp(center: Vector2i, radius: Vector2i, color: Color) -> void:
	for y in range(-radius.y, radius.y + 1):
		var row_fraction := float(y) / radius.y
		var width := floori(radius.x * sqrt(1.0 - row_fraction * row_fraction))
		var row := Rect2i(center.x - width, center.y + y, 2 * width + 1, 1)
		var clipped := row.intersection(Rect2i(Vector2i.ZERO, CANVAS_SIZE))
		if clipped.has_area():
			canvas.fill_rect(clipped, color)
