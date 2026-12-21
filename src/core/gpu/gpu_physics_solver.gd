class_name GpuPhysicsSolver
extends RefCounted

const SHADER_CLEAR_PATH := "res://src/core/gpu/shaders/pass_clear.glsl"
const SHADER_PASS0_PATH := "res://src/core/gpu/shaders/pass0_grid.glsl"
const SHADER_PASS1_PATH := "res://src/core/gpu/shaders/pass1_interactions.glsl"
const SHADER_PASS2_PATH := "res://src/core/gpu/shaders/pass2_integrate.glsl"
const PARTICLE_STRIDE_BYTES: int = 64
const MAX_PARTICLE_CAPACITY: int = 20000 # 최대 2만 개 입자까지 버퍼 재할당 없이 수용
const GRID_CELL_COUNT: int = 16384
const MAX_PER_CELL: int = 64

var _res_clear: RDShaderFile
var _res_pass0: RDShaderFile
var _res_pass1: RDShaderFile
var _res_pass2: RDShaderFile

var _thread: Thread
var _mutex: Mutex
var _running: bool = false

var is_gpu_ready: bool = false
var is_vram_dirty: bool = true

var _pending_ticks: int = 0
var _pending_upload_bytes: PackedByteArray
var _pending_count: int = 0
var _latest_result_bytes: PackedByteArray
var _latest_result_count: int = 0

var _sim_com: Vector2 = Vector2.ZERO
var _sim_total_mass: float = 1000.0
var _sim_grav_const: float = 0.018
var _sim_solar_angle: float = -PI * 0.5
var _sim_solar_intensity: float = 1.6
var _sim_dt: float = 0.0166

func _init() -> void:
	_res_clear = load(SHADER_CLEAR_PATH) as RDShaderFile
	_res_pass0 = load(SHADER_PASS0_PATH) as RDShaderFile
	_res_pass1 = load(SHADER_PASS1_PATH) as RDShaderFile
	_res_pass2 = load(SHADER_PASS2_PATH) as RDShaderFile

	if _res_clear == null or _res_pass0 == null or _res_pass1 == null or _res_pass2 == null:
		push_error("[GPU] 셰이더 리소스 로드 실패")
		return

	_mutex = Mutex.new()
	_thread = Thread.new()
	_running = true
	is_gpu_ready = true
	_thread.start(_gpu_worker_loop)

func shutdown() -> void:
	if _running:
		_running = false
		if _thread != null and _thread.is_started():
			_thread.wait_to_finish()

func mark_dirty() -> void:
	is_vram_dirty = true

func step_burst(pool: ParticlePool, field: WorldField, burst_count: int, dt: float) -> void:
	if not is_gpu_ready or pool.count == 0 or pool.count > MAX_PARTICLE_CAPACITY:
		return

	var upload_data := PackedByteArray()
	if is_vram_dirty:
		upload_data = _pack_pool_to_bytes(pool)
		is_vram_dirty = false

	var result_data := PackedByteArray()
	var result_count: int = 0

	_mutex.lock()
	if not upload_data.is_empty():
		_pending_upload_bytes = upload_data
		_pending_count = pool.count
		_latest_result_bytes = PackedByteArray()

	_sim_com = field.center_of_mass
	_sim_total_mass = field.total_system_mass
	_sim_grav_const = field.gravity_constant
	_sim_solar_angle = field.solar_angle
	_sim_solar_intensity = field.solar_intensity
	_sim_dt = dt
	_pending_ticks = mini(_pending_ticks + burst_count, 1000)

	if not _latest_result_bytes.is_empty() and _latest_result_count == pool.count:
		result_data = _latest_result_bytes
		result_count = _latest_result_count
	_mutex.unlock()

	field.step_rotation(dt * float(burst_count))

	if not result_data.is_empty() and result_count == pool.count:
		_unpack_bytes_to_pool(result_data, pool)
		field.update_center_of_mass(pool)

func _gpu_worker_loop() -> void:
	var rd: RenderingDevice = RenderingServer.create_local_rendering_device()
	if rd == null:
		push_error("[GPU Worker] Local RenderingDevice 생성 실패")
		is_gpu_ready = false
		return

	var sh_clear := _compile_on_rd(rd, _res_clear)
	var sh_p0 := _compile_on_rd(rd, _res_pass0)
	var sh_p1 := _compile_on_rd(rd, _res_pass1)
	var sh_p2 := _compile_on_rd(rd, _res_pass2)
	if not sh_clear.is_valid() or not sh_p0.is_valid() or not sh_p1.is_valid() or not sh_p2.is_valid():
		is_gpu_ready = false
		return

	var pipe_clear := rd.compute_pipeline_create(sh_clear)
	var pipe_p0 := rd.compute_pipeline_create(sh_p0)
	var pipe_p1 := rd.compute_pipeline_create(sh_p1)
	var pipe_p2 := rd.compute_pipeline_create(sh_p2)

	var init_params := PackedByteArray()
	init_params.resize(32)
	var params_buf := rd.uniform_buffer_create(32, init_params)

	var zero_counts := PackedByteArray()
	zero_counts.resize(GRID_CELL_COUNT * 4)
	var counts_buf := rd.storage_buffer_create(zero_counts.size(), zero_counts)

	var zero_indices := PackedByteArray()
	zero_indices.resize(GRID_CELL_COUNT * MAX_PER_CELL * 4)
	var indices_buf := rd.storage_buffer_create(zero_indices.size(), zero_indices)

	# 초기 1회만 고정 최대 용량(20,000입자) 버퍼 할당 -> 행성 충돌 유입 시 free_rid 크래시 0%
	var max_bytes := PackedByteArray()
	max_bytes.resize(MAX_PARTICLE_CAPACITY * PARTICLE_STRIDE_BYTES)
	var buf_a := rd.storage_buffer_create(max_bytes.size(), max_bytes)
	var buf_b := rd.storage_buffer_create(max_bytes.size(), max_bytes)

	var u_in := RDUniform.new()
	u_in.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u_in.binding = 0
	u_in.add_id(buf_a)

	var u_out := RDUniform.new()
	u_out.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u_out.binding = 1
	u_out.add_id(buf_b)

	var u_params := RDUniform.new()
	u_params.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	u_params.binding = 2
	u_params.add_id(params_buf)

	var u_counts := RDUniform.new()
	u_counts.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u_counts.binding = 3
	u_counts.add_id(counts_buf)

	var u_indices := RDUniform.new()
	u_indices.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u_indices.binding = 4
	u_indices.add_id(indices_buf)

	var uniform_set := rd.uniform_set_create([u_in, u_out, u_params, u_counts, u_indices], sh_p1, 0)
	var active_count: int = 0

	print("[GPU Worker] 고정 용량(20,000입자) 무정지 GPU 물리 엔진 가동! (%s)" % rd.get_device_name())

	while _running:
		_mutex.lock()
		var up_bytes := _pending_upload_bytes
		var up_count := _pending_count
		if not up_bytes.is_empty():
			_pending_upload_bytes = PackedByteArray()

		var ticks_to_run: int = mini(_pending_ticks, 12)
		_pending_ticks -= ticks_to_run

		var com := _sim_com
		var total_mass := _sim_total_mass
		var grav_const := _sim_grav_const
		var solar_angle := _sim_solar_angle
		var solar_intensity := _sim_solar_intensity
		var dt := _sim_dt
		_mutex.unlock()

		if not up_bytes.is_empty() and up_count > 0:
			active_count = up_count
			rd.buffer_update(buf_a, 0, up_bytes.size(), up_bytes)

		if ticks_to_run <= 0 or active_count == 0 or not uniform_set.is_valid():
			OS.delay_msec(2)
			continue

		var groups_x: int = ceili(float(active_count) / 128.0)
		var clear_groups: int = ceili(float(GRID_CELL_COUNT) / 128.0)

		for _t in ticks_to_run:
			solar_angle = wrapf(solar_angle + 0.15 * dt, 0.0, TAU)
			var p_bytes := PackedByteArray()
			p_bytes.resize(32)
			p_bytes.encode_float(0, com.x)
			p_bytes.encode_float(4, com.y)
			p_bytes.encode_float(8, total_mass)
			p_bytes.encode_float(12, grav_const)
			p_bytes.encode_float(16, solar_angle)
			p_bytes.encode_float(20, solar_intensity)
			p_bytes.encode_float(24, dt)
			p_bytes.encode_float(28, float(active_count))
			rd.buffer_update(params_buf, 0, 32, p_bytes)

			var cl: int = rd.compute_list_begin()
			rd.compute_list_bind_compute_pipeline(cl, pipe_clear)
			rd.compute_list_bind_uniform_set(cl, uniform_set, 0)
			rd.compute_list_dispatch(cl, clear_groups, 1, 1)
			rd.compute_list_add_barrier(cl)

			rd.compute_list_bind_compute_pipeline(cl, pipe_p0)
			rd.compute_list_bind_uniform_set(cl, uniform_set, 0)
			rd.compute_list_dispatch(cl, groups_x, 1, 1)
			rd.compute_list_add_barrier(cl)

			rd.compute_list_bind_compute_pipeline(cl, pipe_p1)
			rd.compute_list_bind_uniform_set(cl, uniform_set, 0)
			rd.compute_list_dispatch(cl, groups_x, 1, 1)
			rd.compute_list_add_barrier(cl)

			rd.compute_list_bind_compute_pipeline(cl, pipe_p2)
			rd.compute_list_bind_uniform_set(cl, uniform_set, 0)
			rd.compute_list_dispatch(cl, groups_x, 1, 1)
			rd.compute_list_end()

			rd.submit()
			rd.sync()

		var read_bytes_len: int = active_count * PARTICLE_STRIDE_BYTES
		var out_data: PackedByteArray = rd.buffer_get_data(buf_a, 0, read_bytes_len)
		_mutex.lock()
		if _pending_upload_bytes.is_empty():
			_latest_result_bytes = out_data
			_latest_result_count = active_count
		_mutex.unlock()

	rd.free()

func _compile_on_rd(rd: RenderingDevice, shader_file: RDShaderFile) -> RID:
	var spirv: RDShaderSPIRV = shader_file.get_spirv()
	if not spirv.compile_error_compute.is_empty():
		push_error("[GPU Worker] 셰이더 컴파일 오류: %s" % spirv.compile_error_compute)
		return RID()
	return rd.shader_create_from_spirv(spirv)

func _pack_pool_to_bytes(pool: ParticlePool) -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(pool.count * PARTICLE_STRIDE_BYTES)
	for i in pool.count:
		var base: int = i * PARTICLE_STRIDE_BYTES
		var def: ParticleDefinition = pool.definitions[pool.type_ids[i]]
		buf.encode_float(base + 0, pool.positions[i].x)
		buf.encode_float(base + 4, pool.positions[i].y)
		buf.encode_float(base + 8, pool.velocities[i].x)
		buf.encode_float(base + 12, pool.velocities[i].y)
		buf.encode_float(base + 16, 0.0)
		buf.encode_float(base + 20, 0.0)
		buf.encode_float(base + 24, pool.temperatures[i])
		buf.encode_float(base + 28, pool.stored_energies[i])
		buf.encode_s32(base + 32, pool.type_ids[i])
		buf.encode_s32(base + 36, pool.lineage_ids[i])
		buf.encode_s32(base + 40, pool.polarities[i])
		buf.encode_float(base + 44, pool.electric_potentials[i])
		buf.encode_float(base + 48, def.mass)
		buf.encode_float(base + 52, def.radius)
		buf.encode_float(base + 56, def.melting_point)
		buf.encode_float(base + 60, def.boiling_point)
	return buf

func _unpack_bytes_to_pool(buf: PackedByteArray, pool: ParticlePool) -> void:
	for i in pool.count:
		var base: int = i * PARTICLE_STRIDE_BYTES
		pool.positions[i] = Vector2(buf.decode_float(base + 0), buf.decode_float(base + 4))
		pool.velocities[i] = Vector2(buf.decode_float(base + 8), buf.decode_float(base + 12))
		pool.temperatures[i] = buf.decode_float(base + 24)
		pool.stored_energies[i] = buf.decode_float(base + 28)
		pool.lineage_ids[i] = buf.decode_s32(base + 36)
		pool.polarities[i] = buf.decode_s32(base + 40)
		pool.electric_potentials[i] = buf.decode_float(base + 44)
