extends Node

const DEFAULT_PORT: int = 8910
const SERVER_IP: String = "127.0.0.1"
const AUTO_SAVE_INTERVAL_TICKS: int = 108000

var role: String = "observer"
var planet_id: int = 1
var player_id: int = 0
var window_title: String = "Project Genesis"

var sim_speed_mode: int = 1
var _slow_tick_accum: float = 0.0

var _status_label: Label
var _sim_engine: SimulationEngine
var _sync_counter: int = 0
var _ticks_since_last_save: int = 0
var _player_ports: Dictionary = {}

func _ready() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 60
	_parse_cmdline_args()
	_setup_multiplayer_signals()

	if role == "server":
		_start_headless_server()
	else:
		DisplayServer.window_set_title("%s [Planet #%03d]" % [window_title, planet_id])
		_setup_debug_overlay()
		await get_tree().create_timer(0.5).timeout
		_connect_to_server()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and role == "server" and _sim_engine != null:
		PlanetStorage.save_snapshot(planet_id, _sim_engine)
		_sim_engine.shutdown()
		print("[SERVER] 종료 전 행성 #%03d 최종 스냅샷 저장 완료 (Tick: %d)" % [planet_id, _sim_engine.current_tick])

func _physics_process(delta: float) -> void:
	if role != "server" or _sim_engine == null:
		return

	if sim_speed_mode == 0:
		_sync_counter += 1
		if _sync_counter >= 10:
			_sync_counter = 0
			_broadcast_world_state()
			_send_player_sensory_frames()
		return
	elif sim_speed_mode == 2:
		_slow_tick_accum += 1.0
		if _slow_tick_accum < 6.0:
			return
		_slow_tick_accum = 0.0
		_sim_engine.advance_ticks(1, delta)
		_process_lineage_transfers()
		_broadcast_world_state()
		_send_player_sensory_frames()
		return

	_sync_counter += 1
	if _sync_counter >= 6:
		_sync_counter = 0
		var batch_ticks: int = 6
		_sim_engine.advance_ticks(batch_ticks, delta)
		_ticks_since_last_save += batch_ticks

		if _ticks_since_last_save >= AUTO_SAVE_INTERVAL_TICKS:
			_ticks_since_last_save = 0
			var saved_path: String = PlanetStorage.save_snapshot(planet_id, _sim_engine)
			if not saved_path.is_empty():
				print("[SERVER] 행성 #%03d 자동 저장 완료 -> %s" % [planet_id, saved_path.get_file()])

		_process_lineage_transfers()
		_broadcast_world_state()
		_send_player_sensory_frames()

func _process_lineage_transfers() -> void:
	for p_id: int in _player_ports.keys():
		var port: NeuralPort = _player_ports[p_id]
		var status: String = port.check_and_transfer_lineage(_sim_engine.pool)
		if status == "TRANSFERRED_TO_DESCENDANT":
			get_node("/root/WorldSyncBus").notify_lineage_event.rpc_id(p_id, "부모 수명 종료 -> 제 %d 세대 후대 개체로 DNA 계승!" % port.generation_count)
		elif status == "EXTINCT":
			get_node("/root/WorldSyncBus").notify_lineage_event.rpc_id(p_id, "계보 멸종! 새로운 무작위 생명체를 탐색하세요.")

func set_simulation_speed_mode(mode: int) -> void:
	if role != "server":
		return
	sim_speed_mode = clampi(mode, 0, 2)
	var labels := ["⏸️ 일시정지 (플레이어 전용 대기)", "▶️ 표준 창세기 진행", "🐢 저속 실시간 (플레이어 조작 모드)"]
	var msg: String = "시간 흐름 변경 -> %s" % labels[sim_speed_mode]
	print("[SERVER] %s" % msg)
	get_node("/root/WorldSyncBus").notify_storage_status.rpc(msg)
	_broadcast_world_state()

func trigger_meteor_shower(added_count: int) -> void:
	if role != "server" or _sim_engine == null:
		return
	_sim_engine.inject_meteor_matter(added_count)
	var msg: String = "☄️ 외부 운석 물질 +%d 입자 유입! (총 입자: %d개)" % [added_count, _sim_engine.pool.count]
	print("[SERVER] %s" % msg)
	get_node("/root/WorldSyncBus").notify_storage_status.rpc(msg)
	_broadcast_world_state()

func run_genesis_burst(burst_ticks: int) -> void:
	if role != "server" or _sim_engine == null:
		return
	print("[SERVER] 행성 #%03d 창세기 고속 시뮬레이션 실행 (+%d 틱)..." % [planet_id, burst_ticks])
	_sim_engine.advance_ticks(burst_ticks, 0.0166)
	PlanetStorage.save_snapshot(planet_id, _sim_engine)
	_ticks_since_last_save = 0
	_broadcast_world_state()

func manual_save_planet() -> void:
	if role != "server" or _sim_engine == null:
		return
	var saved_path: String = PlanetStorage.save_snapshot(planet_id, _sim_engine)
	_ticks_since_last_save = 0
	var msg: String = "수동 저장 완료 -> %s (Tick: %d)" % [saved_path.get_file(), _sim_engine.current_tick]
	print("[SERVER] %s" % msg)
	get_node("/root/WorldSyncBus").notify_storage_status.rpc(msg)
	_broadcast_world_state()

func rollback_planet_previous() -> void:
	if role != "server" or _sim_engine == null:
		return
	var msg: String = ""
	if PlanetStorage.rollback_to_previous_snapshot(planet_id, _sim_engine):
		_ticks_since_last_save = 0
		for p_id: int in _player_ports.keys():
			assign_neural_port(p_id)
		msg = "⏪ 직전 스냅샷으로 롤백 성공! (복원된 Tick: %d)" % _sim_engine.current_tick
	else:
		msg = "⚠️ 되돌릴 이전 스냅샷이 부족합니다 (최소 2개 이상 필요)"
	print("[SERVER] %s" % msg)
	get_node("/root/WorldSyncBus").notify_storage_status.rpc(msg)
	_broadcast_world_state()

func export_planet_template() -> void:
	if role != "server" or _sim_engine == null:
		return
	var path: String = PlanetStorage.export_as_template(_sim_engine)
	var msg: String = ""
	if not path.is_empty():
		msg = "🌍 공식 템플릿 추출 성공! (%s, Tick: %d)" % [path, _sim_engine.current_tick]
	else:
		msg = "⚠️ 템플릿 추출 실패"
	print("[SERVER] %s" % msg)
	get_node("/root/WorldSyncBus").notify_storage_status.rpc(msg)

func _start_headless_server() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(DEFAULT_PORT, 32)
	if err != OK:
		push_error("[SERVER] 서버 포트 오픈 실패: %s" % err)
		get_tree().quit(1)
		return

	multiplayer.multiplayer_peer = peer
	_sim_engine = SimulationEngine.new()

	if PlanetStorage.load_latest_snapshot(planet_id, _sim_engine):
		print("[SERVER] 행성 #%03d 기존 진행 상태에서 재개 (Tick: %d)" % [planet_id, _sim_engine.current_tick])
	elif PlanetStorage.initialize_planet_from_template(planet_id, _sim_engine):
		print("[SERVER] 신규 행성 #%03d -> 공식 시드 템플릿으로부터 즉시 개척 시작!" % planet_id)
	else:
		var seed_value: int = 20260000 + planet_id * 137
		_sim_engine.initialize_cosmos(seed_value, 4000)
		PlanetStorage.save_snapshot(planet_id, _sim_engine)
		print("[SERVER] 신규 행성 #%03d 본 행성 성운(4,000입자) 창세기 시작 (Seed: %d)" % [planet_id, seed_value])

func _parse_cmdline_args() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--role="):
			role = arg.split("=")[1]
		elif arg.begins_with("--planet-id="):
			planet_id = int(arg.split("=")[1])
		elif arg.begins_with("--player-id="):
			player_id = int(arg.split("=")[1])
		elif arg.begins_with("--window-title="):
			window_title = arg.split("=")[1]

func _broadcast_world_state() -> void:
	if multiplayer.get_peers().is_empty():
		return
	var stats: Dictionary = _sim_engine.verify_conservation()
	stats["planet_id"] = planet_id
	stats["snapshot_count"] = PlanetStorage.list_snapshot_files(planet_id).size()
	stats["speed_mode"] = sim_speed_mode
	stats["escaped_count"] = _sim_engine.field.escaped_particle_count
	var frame_data: Dictionary = {
		"world_radius": _sim_engine.field.escape_radius,
		"center_of_mass": _sim_engine.field.center_of_mass,
		"positions": _sim_engine.pool.positions,
		"type_ids": _sim_engine.pool.type_ids,
		"temperatures": _sim_engine.pool.temperatures,
		"lineage_ids": _sim_engine.pool.lineage_ids,
		"potentials": _sim_engine.pool.electric_potentials,
		"stats": stats
	}
	var raw: PackedByteArray = var_to_bytes(frame_data)
	var compressed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	get_node("/root/WorldSyncBus").broadcast_compressed_frame.rpc(compressed, raw.size())

func _send_player_sensory_frames() -> void:
	var active_peers: PackedInt32Array = multiplayer.get_peers()
	for p_id: int in _player_ports.keys():
		if not active_peers.has(p_id):
			continue
		var port: NeuralPort = _player_ports[p_id]
		var bundle: Dictionary = port.read_sensory_bundle(_sim_engine.pool, _sim_engine.bonds)
		get_node("/root/WorldSyncBus").send_sensory_bundle.rpc_id(p_id, bundle)

func assign_neural_port(p_id: int) -> void:
	var port := NeuralPort.new()
	port.player_id = p_id
	_player_ports[p_id] = port
	if port.bind_random_living_cluster(_sim_engine.pool):
		get_node("/root/WorldSyncBus").notify_lineage_event.rpc_id(p_id, "행성 #%03d 야생 계보 #%d 개체에 신경 접속 성공!" % [planet_id, port.bound_lineage_id])
	else:
		get_node("/root/WorldSyncBus").notify_lineage_event.rpc_id(p_id, "접속 가능한 생물 군집 없음 (창세기 진화 대기)")

func apply_player_impulse(p_id: int, direction: Vector2, strength: float) -> void:
	if _player_ports.has(p_id):
		var port: NeuralPort = _player_ports[p_id]
		port.inject_motor_impulse(_sim_engine.pool, direction, strength)
		if _sim_engine.gpu_solver != null:
			_sim_engine.gpu_solver.mark_dirty()

func _setup_multiplayer_signals() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)

func _connect_to_server() -> void:
	_update_status("행성 #%03d 서버(%s:%d)에 연결 중..." % [planet_id, SERVER_IP, DEFAULT_PORT])
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(SERVER_IP, DEFAULT_PORT)
	if err != OK:
		_update_status("클라이언트 초기화 실패: %s" % err)
		return
	multiplayer.multiplayer_peer = peer

func _on_peer_connected(id: int) -> void:
	if role == "server":
		print("[SERVER] 클라이언트 접속됨 (Peer ID: %d)" % id)

func _on_peer_disconnected(id: int) -> void:
	if role == "server":
		_player_ports.erase(id)
		print("[SERVER] 클라이언트 연결 해제 및 포트 정리 (Peer ID: %d)" % id)

func _on_connected_to_server() -> void:
	match role:
		"observer":
			if is_instance_valid(_status_label):
				_status_label.queue_free()
			var obs_script = load("res://src/view/observer/god_observer_view.gd")
			if obs_script != null:
				add_child(obs_script.new())
		"player":
			if is_instance_valid(_status_label):
				_status_label.queue_free()
			var nl_script = load("res://src/view/neural_link/neural_link_view.gd")
			if nl_script != null:
				add_child(nl_script.new())

func _on_connection_failed() -> void:
	_update_status("서버 연결 실패. Headless Server가 실행 중인지 확인하세요.")

func _setup_debug_overlay() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	_status_label = Label.new()
	_status_label.position = Vector2(32, 32)
	_status_label.add_theme_font_size_override("font_size", 20)
	_status_label.add_theme_color_override("font_color", Color.YELLOW)
	canvas.add_child(_status_label)

func _update_status(text: String) -> void:
	print("[%s] %s" % [role.to_upper(), text.replace("\n", " ")])
	if is_instance_valid(_status_label):
		_status_label.text = text
