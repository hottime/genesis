class_name NeuralLinkView
extends Node2D

var _sensory: Dictionary = {}
var _defs: Dictionary = {}
var _hud_label: Label
var _event_log: String = "대기 중..."

func _ready() -> void:
	_defs = ParticleCatalog.create_default_definitions()
	var sync_bus := get_node("/root/WorldSyncBus")
	sync_bus.sensory_received.connect(_on_sensory_received)
	sync_bus.lineage_event_received.connect(_on_lineage_event)
	_build_player_hud()

	sync_bus.request_possess_random.rpc_id(1)

func _physics_process(_delta: float) -> void:
	if not _sensory.get("connected", false):
		return

	var input_dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if input_dir.length_squared() > 0.01:
		get_node("/root/WorldSyncBus").send_motor_impulse.rpc_id(1, input_dir, 1.0)

func _on_sensory_received(data: Dictionary) -> void:
	_sensory = data
	queue_redraw()
	_update_hud()

func _on_lineage_event(msg: String) -> void:
	_event_log = msg
	_update_hud()

func _draw() -> void:
	var center: Vector2 = get_viewport_rect().size * 0.5
	draw_set_transform(center, 0.0, Vector2(1.4, 1.4))

	draw_arc(Vector2.ZERO, 260.0, 0.0, TAU, 64, Color(0.3, 0.8, 0.6, 0.35), 2.0)

	if not _sensory.get("connected", false):
		return

	var my_lineage: int = _sensory["lineage_id"]
	var my_pol: int = _sensory.get("polarity", 0)
	var positions: PackedVector2Array = _sensory["local_positions"]
	var types: PackedInt32Array = _sensory["local_types"]
	var lineages: PackedInt32Array = _sensory["local_lineages"]
	var polarities: PackedInt32Array = _sensory.get("local_polarities", PackedInt32Array())

	for i in positions.size():
		var def: ParticleDefinition = _defs[types[i]]
		var col: Color = def.color
		draw_circle(positions[i], def.radius, col)

		var lin: int = lineages[i]
		if lin == my_lineage:
			# 내 몸(동일 DNA 계보): 밝은 시안(Cyan) 링
			draw_arc(positions[i], def.radius + 2.0, 0.0, TAU, 12, Color(0.2, 1.0, 0.9, 0.95), 1.6)
		elif lin > 0 and i < polarities.size():
			var pol: int = polarities[i]
			if my_pol != 0 and pol == -my_pol:
				# 교배 가능한 반대 극성(짝) 개체: 황금빛/분홍빛 하이라이트 링
				draw_arc(positions[i], def.radius + 2.2, 0.0, TAU, 12, Color(1.0, 0.55, 0.85, 0.9), 1.5)
			else:
				# 경쟁/포식 관계 타 생물: 붉은빛 테두리
				draw_arc(positions[i], def.radius + 1.8, 0.0, TAU, 12, Color(1.0, 0.35, 0.25, 0.7), 1.2)

func _build_player_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)

	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	canvas.add_child(panel)

	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	_hud_label = Label.new()
	_hud_label.add_theme_font_size_override("font_size", 14)
	vbox.add_child(_hud_label)

	var btn_rebind := Button.new()
	btn_rebind.text = "🔄 다른 야생 생명체 무작위 빙의"
	btn_rebind.pressed.connect(func(): get_node("/root/WorldSyncBus").request_possess_random.rpc_id(1))
	vbox.add_child(btn_rebind)

	_update_hud()

func _update_hud() -> void:
	if not _sensory.get("connected", false):
		_hud_label.text = (
			"[NEURAL LINK - 미연결]\n" +
			"상태: %s\n" +
			"행성에 아직 생물 입자가 적다면 관측자 창에서 '+100 틱'을 눌러 진화를 진행하세요."
		) % _event_log
		return

	var avg_e: float = _sensory.get("avg_energy", 0.0)
	var vitality_tag: String = "가임기 (반대 극성 접촉 시 교배 가능)"
	if avg_e < 1.5:
		vitality_tag = "⚠️ 아사 직전! (빛이나 먹잇감 접촉 필요)"
	elif avg_e < 6.0:
		vitality_tag = "성장/회복 중 (가임 기준 6.0 미만)"

	var pol_val: int = _sensory.get("polarity", 0)
	var pol_str: String = "음극 (陰 -)" if pol_val < 0 else ("양극 (陽 +)" if pol_val > 0 else "중성 (무성)")

	_hud_label.text = (
		"[NEURAL LINK - 제 %d 세대 신경 접속]\n" +
		"DNA 해시: #%X | 생식 극성: %s | 군집: %d개\n" +
		"유전 형질 -> 대사율: %.2fx | 운동력: %.2fx | 내열성: %+.0fK | 흡수율: %.2fx\n" +
		"생체 에너지: 입자당 %.2f [%s]\n" +
		"체온: %.1f K | DNA 신경 전도율(학습도): %.3f\n" +
		"기록: %s"
	) % [
		_sensory["generation"],
		_sensory["lineage_id"],
		pol_str,
		_sensory["cluster_size"],
		_sensory.get("trait_metabolism", 1.0),
		_sensory.get("trait_motility", 1.0),
		_sensory.get("trait_heat_bonus", 0.0),
		_sensory.get("trait_absorption", 1.0),
		avg_e,
		vitality_tag,
		_sensory["temperature"],
		_sensory["dna_conductance"],
		_event_log
	]
