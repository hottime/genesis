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

# --- 스냅샷 수동 저장 및 타임캡슐 롤백 RPC ---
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

@rpc("authority", "reliable")
func notify_storage_status(notice_msg: String) -> void:
	storage_notice_received.emit(notice_msg)

# --- 플레이어 NeuralPort 통신 채널 ---
@rpc("any_peer", "reliable")
func request_possess_random() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("assign_neural_port"):
		main_node.assign_neural_port(sender_id)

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

@rpc("any_peer", "reliable")
func request_export_template() -> void:
	if not multiplayer.is_server():
		return
	var main_node := get_tree().current_scene
	if main_node and main_node.has_method("export_planet_template"):
		main_node.export_planet_template()

