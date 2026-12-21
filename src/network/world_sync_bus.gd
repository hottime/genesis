extends Node

signal frame_received(frame_data: Dictionary)
signal sensory_received(sensory_data: Dictionary)
signal lineage_event_received(event_msg: String)
signal storage_notice_received(notice_msg: String)

@rpc("authority", "unreliable_ordered")
func broadcast_render_frame(frame_data: Dictionary) -> void:
	frame_received.emit(frame_data)

@rpc("any_peer", "reliable")
func request_genesis_burst(burst_ticks: int) -> void:
	if not multiplayer.is_server():
		return
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("run_genesis_burst"):
		main_node.run_genesis_burst(burst_ticks)

@rpc("any_peer", "reliable")
func request_meteor_shower(added_count: int) -> void:
	if not multiplayer.is_server():
		return
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("trigger_meteor_shower"):
		main_node.trigger_meteor_shower(added_count)

@rpc("any_peer", "reliable")
func request_set_speed_mode(mode: int) -> void:
	if not multiplayer.is_server():
		return
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("set_simulation_speed_mode"):
		main_node.set_simulation_speed_mode(mode)

@rpc("any_peer", "reliable")
func request_manual_save() -> void:
	if not multiplayer.is_server():
		return
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("manual_save_planet"):
		main_node.manual_save_planet()

@rpc("any_peer", "reliable")
func request_rollback_previous() -> void:
	if not multiplayer.is_server():
		return
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("rollback_planet_previous"):
		main_node.rollback_planet_previous()

@rpc("any_peer", "reliable")
func request_export_template() -> void:
	if not multiplayer.is_server():
		return
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("export_planet_template"):
		main_node.export_planet_template()

@rpc("authority", "reliable")
func notify_storage_status(notice_msg: String) -> void:
	storage_notice_received.emit(notice_msg)

@rpc("any_peer", "reliable")
func request_possess_random() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("assign_neural_port"):
		main_node.assign_neural_port(sender_id)

@rpc("authority", "unreliable_ordered")
func broadcast_compressed_frame(compressed_data: PackedByteArray, raw_size: int) -> void:
	var raw: PackedByteArray = compressed_data.decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if not raw.is_empty():
		var frame_data: Dictionary = bytes_to_var(raw)
		frame_received.emit(frame_data)

@rpc("authority", "unreliable_ordered")
func send_sensory_bundle(sensory_data: Dictionary) -> void:
	sensory_received.emit(sensory_data)

@rpc("authority", "reliable")
func notify_lineage_event(event_msg: String) -> void:
	lineage_event_received.emit(event_msg)

@rpc("any_peer", "unreliable_ordered")
func send_motor_impulse(direction: Vector2, strength: float) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("apply_player_impulse"):
		main_node.apply_player_impulse(sender_id, direction, strength)
