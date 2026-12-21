extends Node

const DEFAULT_PORT: int = 8910
const SERVER_IP: String = "127.0.0.1"
const AUTO_SAVE_INTERVAL_TICKS: int = 108000 # 60Hz 기준 10초마다 자동 백업

var role: String = "observer"
var planet_id: int = 1
var player_id: int = 0
var window_title: String = "Project Genesis"

var _status_label: Label
var _sim_engine: SimulationEngine
var _sync_counter: int = 0
var _ticks_since_last_save: int = 0
var _player_ports: Dictionary = {}

func _ready() -> void:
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
	# 서버 종료 시 중단 직전 상태 긴급 저장
	if what == NOTIFICATION_WM_CLOSE_REQUEST and role == "server" and _sim_engine != null:
		PlanetStorage.save_snapshot(planet_id, _sim_engine)
		print("[SERVER] 종료 전 행성 #%03d 최종 스냅샷 저장 완료 (Tick: %d)" % [planet_id, _sim_engine.current_tick])

func _physics_process(delta: float) -> void:
	if role != "server" or _sim_engine == null:
		return

	_sim_engine.advance_ticks(1, delta)
	_ticks_since_last_save += 1

	# 주기적 자동 저장 (중단 대비)
	if _ticks_since_last_save >= AUTO_SAVE_INTERVAL_TICKS:
		_ticks_since_last_save = 0
		var saved_path: String = PlanetStorage.save_snapshot(planet_id, _sim_engine)
		if not saved_path.is_empty():
			print("[SERVER] 행성 #%03d 자동 저장 완료 -> %s" % [planet_id, saved_path.get_file()])

	# 플레이어 후대 계승 감시
	for p_id: int in _player_ports.keys():
		var port: NeuralPort = _player_ports[p_id]
		var status: String = port.check_and_transfer_lineage(_sim_engine.pool)
		if status == "TRANSFERRED_TO_DESCENDANT":
			get_node("/root/WorldSyncBus").notify_lineage_event.rpc_id(p_id, "부모 수명 종료 -> 제 %d 세대 후대 개체로 DNA 계승!" % port.generation_count)
		elif status == "EXTINCT":
			get_node("/root/WorldSyncBus").notify_lineage_event.rpc_id(p_id, "계보 멸종! 새로운 무작위 생명체를 탐색하세요.")

	_sync_counter += 1
	if _sync_counter >= 2:
		_sync_counter = 0
		_broadcast_world_state()
		_send_player_sensory_frames()

func run_genesis_burst(burst_ticks: int) -> void:
	if role != "server" or _sim_engine == null:
		return
	print("[SERVER] 행성 #%03d 창세기 고속 시뮬레이션 실행 (+%d 틱)..." % [planet_id, burst_ticks])
	_sim_engine.advance_ticks(burst_ticks, 0.0166)
	# 창세기 고속 진화 직후에는 즉시 스냅샷 저장
	PlanetStorage.save_snapshot(planet_id, _sim_engine)
	_ticks_since_last_save = 0
	_broadcast_world_state()

func _start_headless_server() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(DEFAULT_PORT, 32)
	if err != OK:
		push_error("[SERVER] 서버 포트 오픈 실패: %s" % err)
		get_tree().quit(1)
		return

	multiplayer.multiplayer_peer = peer
	_sim_engine = SimulationEngine.new()

	# 1순위: 해당 행성 번호에 이미 진행 중이던 저장본이 있으면 이어서 복구
	if PlanetStorage.load_latest_snapshot(planet_id, _sim_engine):
		print("[SERVER] 행성 #%03d 기존 진행 상태에서 재개 (Tick: %d)" % [planet_id, _sim_engine.current_tick])
	# 2순위: 신규 행성이고 검증된 공식 템플릿(genesis_base_v1.bin)이 있으면 즉시 복제 시작
	elif PlanetStorage.initialize_planet_from_template(planet_id, _sim_engine):
		print("[SERVER] 신규 행성 #%03d -> 공식 시드 템플릿으로부터 즉시 개척 시작!" % planet_id)
	# 3순위: 템플릿조차 없는 최초 개발 단계라면 원시 성운부터 창세기 시작
	else:
		var seed_value: int = 20260000 + planet_id * 137
		_sim_engine.initialize_cosmos(seed_value, 1500)
		PlanetStorage.save_snapshot(planet_id, _sim_engine)
		print("[SERVER] 신규 행성 #%03d 원시 성운 창세기 시작 (Seed: %d)" % [planet_id, seed_value])

# 관측자의 '공식 템플릿 추출' 요청 처리 메서드 추가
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

# --- 이하 네트워크 연결 및 오버레이 메서드는 기존과 동일 ---
func _broadcast_world_state() -> void:
	if multiplayer.get_peers().is_empty():
		return
	var stats: Dictionary = _sim_engine.verify_conservation()
	stats["planet_id"] = planet_id
	stats["snapshot_count"] = PlanetStorage.list_snapshot_files(planet_id).size()
	var frame_data: Dictionary = {
		"world_radius": _sim_engine.field.world_radius,
		"center_of_mass": _sim_engine.field.center_of_mass,
		"positions": _sim_engine.pool.positions,
		"type_ids": _sim_engine.pool.type_ids,
		"temperatures": _sim_engine.pool.temperatures,
		"lineage_ids": _sim_engine.pool.lineage_ids,
		"bond_a": _sim_engine.bonds.bond_a,
		"bond_b": _sim_engine.bonds.bond_b,
		"conductances": _sim_engine.bonds.bond_conductances,
		"stats": stats
	}
	get_node("/root/WorldSyncBus").broadcast_render_frame.rpc(frame_data)

func _send_player_sensory_frames() -> void:
	for p_id: int in _player_ports.keys():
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
		print("[SERVER] 클라이언트 연결 해제됨 (Peer ID: %d)" % id)

func _on_connected_to_server() -> void:
	match role:
		"observer":
			if is_instance_valid(_status_label):
				_status_label.queue_free()
			add_child(GodObserverView.new())
		"player":
			if is_instance_valid(_status_label):
				_status_label.queue_free()
			add_child(NeuralLinkView.new())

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
		# 롤백 후 플레이어들의 신경 연결도 새 시점 기준으로 재동기화
		for p_id: int in _player_ports.keys():
			assign_neural_port(p_id)
		msg = "⏪ 직전 스냅샷으로 롤백 성공! (복원된 Tick: %d)" % _sim_engine.current_tick
	else:
		msg = "⚠️ 되돌릴 이전 스냅샷이 부족합니다 (최소 2개 이상 필요)"
	print("[SERVER] %s" % msg)
	get_node("/root/WorldSyncBus").notify_storage_status.rpc(msg)
	_broadcast_world_state()
