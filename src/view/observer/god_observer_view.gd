class_name GodObserverView
extends Node2D

var _latest_frame: Dictionary = {}
var _defs: Dictionary = {}

var _cam_offset: Vector2 = Vector2.ZERO
var _cam_zoom: float = 0.45
var _is_dragging: bool = false
var _drag_start: Vector2 = Vector2.ZERO

var _hud_label: Label
var _event_log_label: Label
var _storage_notice: String = "자동 백업 활성 (30분 주기)"
var _highlight_life: bool = true
var _auto_track_life: bool = false

var _event_feed: Array[String] = []
var _prev_species_count: int = 0

var _multimesh_node: MultiMeshInstance2D
var _multimesh: MultiMesh

func _ready() -> void:
	_defs = ParticleCatalog.create_default_definitions()
	_setup_multimesh()

	var sync_bus := get_node("/root/WorldSyncBus")
	sync_bus.frame_received.connect(_on_frame_received)
	sync_bus.storage_notice_received.connect(_on_storage_notice)
	_build_observer_hud()

func _setup_multimesh() -> void:
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_2D
	_multimesh.use_colors = true

	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 12
	sphere.rings = 4
	_multimesh.mesh = sphere

	_multimesh_node = MultiMeshInstance2D.new()
	_multimesh_node.multimesh = _multimesh
	add_child(_multimesh_node)

func _process(delta: float) -> void:
	if not _auto_track_life or _latest_frame.is_empty():
		return
	var positions: PackedVector2Array = _latest_frame["positions"]
	var lineage_ids: PackedInt32Array = _latest_frame["lineage_ids"]
	var potentials: PackedFloat32Array = _latest_frame.get("potentials", PackedFloat32Array())
	if positions.is_empty():
		return

	var target_pos: Vector2 = _latest_frame.get("center_of_mass", Vector2.ZERO)
	for i in lineage_ids.size():
		if i < potentials.size() and potentials[i] < -500.0:
			continue
		if lineage_ids[i] > 0:
			target_pos = positions[i]
			break

	var desired_offset: Vector2 = -target_pos * _cam_zoom
	_cam_offset = _cam_offset.lerp(desired_offset, 5.0 * delta)
	_update_camera_transform()

func _update_camera_transform() -> void:
	var com: Vector2 = _latest_frame.get("center_of_mass", Vector2.ZERO)
	var viewport_center: Vector2 = get_viewport_rect().size * 0.5 + _cam_offset - (com * _cam_zoom)
	if is_instance_valid(_multimesh_node):
		_multimesh_node.position = viewport_center
		_multimesh_node.scale = Vector2(_cam_zoom, _cam_zoom)
	queue_redraw()


func _on_frame_received(frame_data: Dictionary) -> void:
	_latest_frame = frame_data
	_check_world_events(frame_data["stats"])
	_sync_multimesh_instances()
	_update_camera_transform()
	_update_hud_text()

func _sync_multimesh_instances() -> void:
	if _latest_frame.is_empty() or _multimesh == null:
		return

	var positions: PackedVector2Array = _latest_frame["positions"]
	var type_ids: PackedInt32Array = _latest_frame["type_ids"]
	var temperatures: PackedFloat32Array = _latest_frame["temperatures"]
	var lineage_ids: PackedInt32Array = _latest_frame["lineage_ids"]
	var potentials: PackedFloat32Array = _latest_frame.get("potentials", PackedFloat32Array())

	var count: int = positions.size()
	if _multimesh.instance_count != count:
		_multimesh.instance_count = count

	for i in count:
		if i < potentials.size() and potentials[i] < -500.0:
			_multimesh.set_instance_transform_2d(i, Transform2D(0.0, Vector2.ZERO, 0.0, Vector2.ZERO))
			continue

		var def: ParticleDefinition = _defs[type_ids[i]]
		var dna: int = lineage_ids[i]
		var r: float = def.radius + (1.4 if (_highlight_life and dna > 0) else 0.0)
		var xform := Transform2D(0.0, Vector2(r, r), 0.0, positions[i])
		_multimesh.set_instance_transform_2d(i, xform)

		var col: Color = def.color
		if _highlight_life and dna > 0:
			var hue: float = float((dna ^ (dna >> 8) ^ (dna >> 16)) & 0xFF) / 255.0
			col = Color.from_hsv(hue, 0.85, 1.0, 1.0)
		else:
			var heat_glow: float = clampf((temperatures[i] - 500.0) / 2500.0, 0.0, 0.85)
			col = col.lerp(Color(1.0, 0.35, 0.05), heat_glow)

		_multimesh.set_instance_color(i, col)

func _check_world_events(stats: Dictionary) -> void:
	var current_species: int = int(stats.get("species_count", 0))
	var current_tick: int = int(stats.get("tick", 0))
	if current_species > _prev_species_count:
		var diff: int = current_species - _prev_species_count
		_push_event("[Tick %d] 🧬 신규 DNA 계보 +%d종 분화! (총 %d종)" % [current_tick, diff, current_species])
	elif current_species < _prev_species_count:
		var lost: int = _prev_species_count - current_species
		_push_event("[Tick %d] 💀 %d개 계보 소멸 (잔존 %d종)" % [current_tick, lost, current_species])
	_prev_species_count = current_species

func _push_event(msg: String) -> void:
	_event_feed.append(msg)
	if _event_feed.size() > 8:
		_event_feed.pop_front()
	if is_instance_valid(_event_log_label):
		_event_log_label.text = "[실시간 자연사 관측 로그]\n" + "\n".join(_event_feed)

func _on_storage_notice(msg: String) -> void:
	_storage_notice = msg
	_push_event(msg)
	_update_hud_text()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_cam_zoom = clampf(_cam_zoom * 1.15, 0.1, 4.0)
			_update_camera_transform()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_cam_zoom = clampf(_cam_zoom * 0.85, 0.1, 4.0)
			_update_camera_transform()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_is_dragging = event.pressed
			_drag_start = event.position
	elif event is InputEventMouseMotion and _is_dragging:
		_cam_offset += event.position - _drag_start
		_drag_start = event.position
		_update_camera_transform()

func _draw() -> void:
	var com: Vector2 = _latest_frame.get("center_of_mass", Vector2.ZERO)
	var viewport_center: Vector2 = get_viewport_rect().size * 0.5 + _cam_offset - (com * _cam_zoom)
	draw_set_transform(viewport_center, 0.0, Vector2(_cam_zoom, _cam_zoom))

	var escape_radius: float = _latest_frame.get("world_radius", 850.0)

	draw_arc(com, escape_radius, 0.0, TAU, 96, Color(0.2, 0.35, 0.5, 0.4), 2.5)
	draw_line(com + Vector2(-12, 0), com + Vector2(12, 0), Color(1.0, 0.6, 0.2, 0.5), 1.5)
	draw_line(com + Vector2(0, -12), com + Vector2(0, 12), Color(1.0, 0.6, 0.2, 0.5), 1.5)

func _build_observer_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)

	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	canvas.add_child(panel)

	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	_hud_label = Label.new()
	_hud_label.text = "[God Observer] 서버 데이터 수신 대기 중..."
	_hud_label.add_theme_font_size_override("font_size", 14)
	vbox.add_child(_hud_label)

	var row1 := HBoxContainer.new()
	vbox.add_child(row1)

	var btn_100 := Button.new()
	btn_100.text = "⏩ +100 틱"
	btn_100.pressed.connect(func(): get_node("/root/WorldSyncBus").request_genesis_burst.rpc_id(1, 100))
	row1.add_child(btn_100)

	var btn_500 := Button.new()
	btn_500.text = "⏭️ +500 틱"
	btn_500.pressed.connect(func(): get_node("/root/WorldSyncBus").request_genesis_burst.rpc_id(1, 500))
	row1.add_child(btn_500)

	var btn_meteor := Button.new()
	btn_meteor.text = "☄️ 외부 물질 유입 (+400)"
	btn_meteor.pressed.connect(func(): get_node("/root/WorldSyncBus").request_meteor_shower.rpc_id(1, 400))
	row1.add_child(btn_meteor)

	var btn_track := Button.new()
	btn_track.text = "🎯 현미경 추적"
	btn_track.pressed.connect(func():
		_auto_track_life = not _auto_track_life
		if _auto_track_life:
			_cam_zoom = 1.8
		btn_track.text = "🎯 추적 중" if _auto_track_life else "🎯 현미경 추적"
	)
	row1.add_child(btn_track)

	var row2 := HBoxContainer.new()
	vbox.add_child(row2)

	var btn_pause := Button.new()
	btn_pause.text = "⏸️ 일시정지"
	btn_pause.pressed.connect(func(): get_node("/root/WorldSyncBus").request_set_speed_mode.rpc_id(1, 0))
	row2.add_child(btn_pause)

	var btn_slow := Button.new()
	btn_slow.text = "🐢 저속 (플레이어 모드)"
	btn_slow.pressed.connect(func(): get_node("/root/WorldSyncBus").request_set_speed_mode.rpc_id(1, 2))
	row2.add_child(btn_slow)

	var btn_normal := Button.new()
	btn_normal.text = "▶️ 표준 창세기"
	btn_normal.pressed.connect(func(): get_node("/root/WorldSyncBus").request_set_speed_mode.rpc_id(1, 1))
	row2.add_child(btn_normal)

	var row3 := HBoxContainer.new()
	vbox.add_child(row3)

	var btn_save := Button.new()
	btn_save.text = "💾 수동 저장"
	btn_save.pressed.connect(func(): get_node("/root/WorldSyncBus").request_manual_save.rpc_id(1))
	row3.add_child(btn_save)

	var btn_rollback := Button.new()
	btn_rollback.text = "⏪ 직전 롤백"
	btn_rollback.pressed.connect(func(): get_node("/root/WorldSyncBus").request_rollback_previous.rpc_id(1))
	row3.add_child(btn_rollback)

	var btn_template := Button.new()
	btn_template.text = "🌍 공식 템플릿 추출"
	btn_template.pressed.connect(func(): get_node("/root/WorldSyncBus").request_export_template.rpc_id(1))
	row3.add_child(btn_template)

	var event_panel := PanelContainer.new()
	event_panel.position = Vector2(16, 245)
	canvas.add_child(event_panel)

	_event_log_label = Label.new()
	_event_log_label.text = "[실시간 자연사 관측 로그]\n관측 대기 중..."
	_event_log_label.add_theme_font_size_override("font_size", 13)
	_event_log_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.8))
	event_panel.add_child(_event_log_label)

func _update_hud_text() -> void:
	if _latest_frame.is_empty():
		return
	var stats: Dictionary = _latest_frame["stats"]
	var speed_names := ["일시정지", "표준 창세기", "저속(플레이어)"]
	var s_mode: int = int(stats.get("speed_mode", 1))
	var total_p: int = int(stats["total_particles"])
	var escaped_p: int = int(stats.get("escaped_count", 0))
	var planet_p: int = total_p - escaped_p

	_hud_label.text = (
		"[GOD OBSERVER - 행성 #%03d 모니터 (%s)]\n" +
		"경과 틱: %d | 본 행성 입자: %d개 (우주 탈출: %d개)\n" +
		"생물 입자: %d개 (분화된 DNA 계보: %d종)\n" +
		"질량 보존 오차: %.5f%% | 저장본 수: %d개\n" +
		"상태 알림: %s"
	) % [
		stats.get("planet_id", 1),
		speed_names[clampi(s_mode, 0, 2)],
		stats["tick"],
		planet_p,
		escaped_p,
		stats["living_particles"],
		stats["species_count"],
		stats["mass_error_ratio"] * 100.0,
		stats.get("snapshot_count", 0),
		_storage_notice
	]
