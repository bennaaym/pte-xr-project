# Historical session helper; see benchmarks/archive/README.md.
extends SceneTree

var server := TCPServer.new()
var peer: StreamPeerTCP
var packet := PacketPeerStream.new()
var base := OS.get_environment("PTE_ROOT").path_join("benchmark-tools") + "/"
var log_file: FileAccess
var last_id := ""
var elapsed := 0.0

func _initialize() -> void:
	if OS.get_environment("PTE_ENABLE_ARCHIVED_DEVICE_SCRIPTS") != "1" or OS.get_environment("PTE_ROOT").is_empty():
		push_error("Archived debugger helper: read benchmarks/archive/README.md and configure PTE_ROOT before use.")
		quit(1)
		return
	log_file = FileAccess.open(base + "debug-messages.jsonl", FileAccess.WRITE)
	var error := server.listen(6008, "127.0.0.1")
	if error != OK:
		push_error("Listen failed: " + str(error))
		quit(1)
	print("Benchmark debug listener ready on localhost:6008")

func safe(value: Variant) -> Variant:
	if value is EncodedObjectAsID:
		return {"object_id": str(value.get_object_id())}
	if value is Object:
		return {"class": value.get_class(), "instance_id": str(value.get_instance_id())}
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(safe(item))
		return result
	if value is Dictionary:
		var result := {}
		for key in value:
			result[str(key)] = safe(value[key])
		return result
	if value is NodePath or value is StringName:
		return str(value)
	return value

func convert_value(value: Variant) -> Variant:
	if value is Dictionary and value.has("nodepath"):
		return NodePath(value.nodepath)
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(convert_value(item))
		return result
	return value

func record(kind: String, data: Variant) -> void:
	log_file.store_line(JSON.stringify({"host_ms": Time.get_unix_time_from_system() * 1000, "kind": kind, "data": safe(data)}))
	log_file.flush()

func _process(delta: float) -> bool:
	if peer == null:
		if server.is_connection_available():
			peer = server.take_connection()
			packet.stream_peer = peer
			print("Quest debugger connected")
			record("connected", true)
		return false
	peer.poll()
	while packet.get_available_packet_count() > 0:
		var msg = packet.get_var()
		record("received", msg)
	elapsed += delta
	if elapsed > 0.1:
		elapsed = 0.0
		if FileAccess.file_exists(base + "command.json"):
			var cmd = JSON.parse_string(FileAccess.get_file_as_string(base + "command.json"))
			if cmd is Dictionary and str(cmd.id) != last_id:
				last_id = str(cmd.id)
				for message in cmd.messages:
					var wire := [str(message[0]), 1, convert_value(message[1])]
					var error := packet.put_var(wire)
					record("sent", {"id": last_id, "message": wire, "error": error})
				print("Sent command batch: " + last_id)
	return false
