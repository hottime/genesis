class_name PlanetStorage
extends RefCounted

const BASE_DIR: String = "res://saves/planets" # user://planets 에서 변경
const TEMPLATE_DIR: String = "res://data/templates"
const DEFAULT_TEMPLATE_NAME: String = "genesis_base_v1.bin"
const MAX_SNAPSHOTS_PER_PLANET: int = 10

static func get_planet_dir(planet_id: int) -> String:
	return "%s/planet_%03d" % [BASE_DIR, planet_id]

## [개발자용] 현재 검증된 행성 상태를 공식 시드 템플릿(res://data/templates/)으로 추출
static func export_as_template(engine: SimulationEngine, template_name: String = DEFAULT_TEMPLATE_NAME) -> String:
	DirAccess.make_dir_recursive_absolute(TEMPLATE_DIR)
	var file_path: String = "%s/%s" % [TEMPLATE_DIR, template_name]
	if _write_compressed_snapshot(file_path, engine):
		print("[TEMPLATE] 공식 시드 행성 템플릿 추출 완료 -> %s (Tick: %d)" % [file_path, engine.current_tick])
		return file_path
	return ""

## 신규 행성 오픈 시 검증된 템플릿을 복제하여 0초 만에 시작 (템플릿 없으면 false 반환)
static func initialize_planet_from_template(planet_id: int, engine: SimulationEngine, template_name: String = DEFAULT_TEMPLATE_NAME) -> bool:
	var template_path: String = "%s/%s" % [TEMPLATE_DIR, template_name]
	if not FileAccess.file_exists(template_path):
		return false

	if _load_snapshot_file(template_path, planet_id, engine):
		# 템플릿의 기존 진행 틱을 0으로 리셋할지, 지질 역사 틱을 그대로 이어갈지 선택 (여기서는 역사 계승 후 첫 스냅샷 저장)
		save_snapshot(planet_id, engine)
		print("[STORAGE] 행성 #%03d -> 공식 템플릿(%s) 기반으로 즉시 생성 완료!" % [planet_id, template_name])
		return true
	return false

static func save_snapshot(planet_id: int, engine: SimulationEngine) -> String:
	var dir_path: String = get_planet_dir(planet_id)
	DirAccess.make_dir_recursive_absolute(dir_path)

	var file_path: String = "%s/tick_%09d.bin" % [dir_path, engine.current_tick]
	if _write_compressed_snapshot(file_path, engine):
		_cleanup_old_snapshots(dir_path)
		return file_path
	return ""

static func load_latest_snapshot(planet_id: int, engine: SimulationEngine) -> bool:
	var files: Array[String] = list_snapshot_files(planet_id)
	if files.is_empty():
		return false
	return _load_snapshot_file("%s/%s" % [get_planet_dir(planet_id), files.back()], planet_id, engine)

static func rollback_to_previous_snapshot(planet_id: int, engine: SimulationEngine) -> bool:
	var dir_path: String = get_planet_dir(planet_id)
	var files: Array[String] = list_snapshot_files(planet_id)
	if files.size() < 2:
		return false

	var current_latest: String = files.pop_back()
	var dir := DirAccess.open(dir_path)
	if dir != null:
		dir.remove(current_latest)

	var target_file: String = files.back()
	return _load_snapshot_file("%s/%s" % [dir_path, target_file], planet_id, engine)

static func list_snapshot_files(planet_id: int) -> Array[String]:
	var dir_path: String = get_planet_dir(planet_id)
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return []

	var bin_files: Array[String] = []
	for f in dir.get_files():
		if f.ends_with(".bin"):
			bin_files.append(f)

	bin_files.sort()
	return bin_files

static func _write_compressed_snapshot(file_path: String, engine: SimulationEngine) -> bool:
	var raw_bytes: PackedByteArray = engine.export_snapshot()
	var compressed: PackedByteArray = raw_bytes.compress(FileAccess.COMPRESSION_ZSTD)

	var file := FileAccess.open(file_path, FileAccess.WRITE)
	if file == null:
		push_error("[STORAGE] 파일 쓰기 실패: %s" % file_path)
		return false

	file.store_64(raw_bytes.size())
	file.store_buffer(compressed)
	file.close()
	return true

static func _load_snapshot_file(full_path: String, planet_id: int, engine: SimulationEngine) -> bool:
	var file := FileAccess.open(full_path, FileAccess.READ)
	if file == null:
		push_error("[STORAGE] 파일 읽기 실패: %s" % full_path)
		return false

	var original_size: int = file.get_64()
	var compressed: PackedByteArray = file.get_buffer(file.get_length() - 8)
	file.close()

	var raw_bytes: PackedByteArray = compressed.decompress(original_size, FileAccess.COMPRESSION_ZSTD)
	if raw_bytes.is_empty():
		return false

	engine.import_snapshot(raw_bytes)
	engine.initial_total_mass = engine.pool.get_total_mass()
	engine.initial_total_energy = engine.pool.get_total_energy()
	print("[STORAGE] 행성 #%03d 로드 완료 -> %s (Tick: %d)" % [planet_id, full_path.get_file(), engine.current_tick])
	return true

static func _cleanup_old_snapshots(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return

	var bin_files: Array[String] = []
	for f in dir.get_files():
		if f.ends_with(".bin"):
			bin_files.append(f)

	bin_files.sort()
	while bin_files.size() > MAX_SNAPSHOTS_PER_PLANET:
		var oldest: String = bin_files.pop_front()
		dir.remove(oldest)
