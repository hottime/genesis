class_name PhysicsSolver
extends RefCounted

var _spatial_grid: Dictionary = {}
const CELL_SIZE: float = 16.0
const HEAT_LOSS_PER_IMPULSE: float = 0.05

func step(pool: ParticlePool, bonds: BondGraph, field: WorldField, dt: float) -> void:
	field.step_rotation(dt)
	_build_spatial_hash(pool)
	step_external_fields(pool, field, dt)
	step_thermodynamics(pool, bonds, field, dt)
	step_chemical_and_replication(pool, bonds, dt)
	step_neural_and_plasticity(pool, bonds, field, dt)
	step_mechanics_and_collisions(pool, bonds, dt)

func _build_spatial_hash(pool: ParticlePool) -> void:
	_spatial_grid.clear()
	for i in pool.count:
		var cell := Vector2i(floori(pool.positions[i].x / CELL_SIZE), floori(pool.positions[i].y / CELL_SIZE))
		if not _spatial_grid.has(cell):
			_spatial_grid[cell] = []
		_spatial_grid[cell].append(i)

func _decode_dna_metabolism(dna: int) -> float:
	var gene: int = dna & 0xFF
	return lerpf(0.55, 1.45, float(gene) / 255.0)

func _decode_dna_motility(dna: int) -> float:
	var gene: int = (dna >> 8) & 0xFF
	return lerpf(0.65, 1.55, float(gene) / 255.0)

func _decode_dna_heat_tolerance(dna: int) -> float:
	var gene: int = (dna >> 16) & 0xFF
	return lerpf(-100.0, 280.0, float(gene) / 255.0)

func _decode_dna_absorption(dna: int) -> float:
	var gene: int = (dna >> 24) & 0x7F
	return lerpf(0.65, 1.45, float(gene) / 127.0)

func _mutate_dna(dna: int, mutation_chance: float = 0.30) -> int:
	var mutated: int = dna
	if randf() < mutation_chance:
		var bit_pos: int = randi_range(0, 30)
		mutated ^= (1 << bit_pos)
	if randf() < (mutation_chance * 0.35):
		var bit_pos2: int = randi_range(0, 30)
		mutated ^= (1 << bit_pos2)
	return maxi(1, mutated & 0x7FFFFFFF)

func _count_set_bits(n: int) -> int:
	var bits: int = 0
	var val: int = n & 0x7FFFFFFF
	while val > 0:
		bits += val & 1
		val >>= 1
	return bits

# ==============================================================================
# 1. 외부 필드 (자체 중력 + 열부력/맨틀 대류 + 중금속 자연 내핵 발열)
# ==============================================================================
func step_external_fields(pool: ParticlePool, field: WorldField, dt: float) -> void:
	field.update_center_of_mass(pool)

	for i in pool.count:
		var def: ParticleDefinition = pool.definitions[pool.type_ids[i]]
		var pos: Vector2 = pool.positions[i]
		var up_dir: Vector2 = (pos - field.center_of_mass).normalized()
		if up_dir.length_squared() < 0.01:
			up_dir = Vector2.UP

		var grav_force: Vector2 = field.get_gravity_at(pos) * def.mass

		# 열부력 (뜨거워진 마그마와 가스가 위로 솟구치는 대류 현상)
		var temp: float = pool.temperatures[i]
		if temp > 320.0:
			var buoyancy_factor: float = clampf((temp - 320.0) / 1100.0, 0.0, 1.6)
			if temp > def.boiling_point:
				buoyancy_factor *= 1.5
			elif temp > def.melting_point:
				buoyancy_factor *= 1.2
			grav_force += up_dir * (grav_force.length() * buoyancy_factor)

		pool.forces[i] = grav_force

		# 방사성 중금속(CORE_METAL)의 자연 붕괴열 -> 중심으로 모이면 스스로 초고온 핵 형성
		if def.type_id == ParticleDefinition.Type.CORE_METAL:
			pool.temperatures[i] = minf(4200.0, pool.temperatures[i] + 35.0 * dt)

# ==============================================================================
# 2. 열역학 (고체 열전도 + 비결합 대류 열전도 + 우주 복사 냉각)
# ==============================================================================
func step_thermodynamics(pool: ParticlePool, bonds: BondGraph, field: WorldField, dt: float) -> void:
	for b in bonds.get_bond_count():
		var a: int = bonds.bond_a[b]
		var c: int = bonds.bond_b[b]
		var def_a: ParticleDefinition = pool.definitions[pool.type_ids[a]]
		var def_c: ParticleDefinition = pool.definitions[pool.type_ids[c]]
		var cond: float = minf(def_a.thermal_conductivity, def_c.thermal_conductivity)
		var delta_t: float = (pool.temperatures[c] - pool.temperatures[a]) * cond * dt
		pool.temperatures[a] += delta_t
		pool.temperatures[c] -= delta_t

	for i in pool.count:
		var cell := Vector2i(floori(pool.positions[i].x / CELL_SIZE), floori(pool.positions[i].y / CELL_SIZE))
		var def_i: ParticleDefinition = pool.definitions[pool.type_ids[i]]
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var n_cell := cell + Vector2i(dx, dy)
				if not _spatial_grid.has(n_cell):
					continue
				for j: int in _spatial_grid[n_cell]:
					if j <= i:
						continue
					if pool.positions[i].distance_squared_to(pool.positions[j]) <= (CELL_SIZE * CELL_SIZE):
						var def_j: ParticleDefinition = pool.definitions[pool.type_ids[j]]
						var contact_cond: float = minf(def_i.thermal_conductivity, def_j.thermal_conductivity) * 0.35
						var dt_heat: float = (pool.temperatures[j] - pool.temperatures[i]) * contact_cond * dt
						pool.temperatures[i] += dt_heat
						pool.temperatures[j] -= dt_heat

	# 질량 중심에서 멀어질수록(지표면 및 상층 대기) 우주 공간으로 복사열 방출
	for i in pool.count:
		var dist: float = pool.positions[i].distance_to(field.center_of_mass)
		if dist > 90.0:
			var altitude_ratio: float = clampf((dist - 90.0) / 450.0, 0.12, 1.0)
			var cooling_rate: float = 16.0 * altitude_ratio
			pool.temperatures[i] = maxf(255.0, pool.temperatures[i] - cooling_rate * dt)

# ==============================================================================
# 3. 화학 결합, 암석 재결정화, 원시 수프 자연 발생 및 돌연변이 복제
# ==============================================================================
func step_chemical_and_replication(pool: ParticlePool, bonds: BondGraph, dt: float) -> void:
	for i in pool.count:
		var def_i: ParticleDefinition = pool.definitions[pool.type_ids[i]]
		var dna_i: int = pool.lineage_ids[i]
		var heat_tol_i: float = _decode_dna_heat_tolerance(dna_i) if dna_i > 0 else 0.0

		if dna_i > 0:
			var meta_rate: float = _decode_dna_metabolism(dna_i)
			pool.stored_energies[i] -= (0.06 * meta_rate) * dt
			pool.temperatures[i] += (0.02 * meta_rate) * dt
			if pool.stored_energies[i] <= 0.0:
				pool.stored_energies[i] = 0.0
				pool.lineage_ids[i] = 0
				pool.polarities[i] = 0
				dna_i = 0
		else:
			var temp: float = pool.temperatures[i]
			if temp >= 280.0 and temp <= 550.0:
				pool.stored_energies[i] = minf(25.0, pool.stored_energies[i] + 0.85 * dt)

		if pool.bond_counts[i] >= def_i.max_bonds or pool.temperatures[i] > (def_i.melting_point + heat_tol_i):
			continue

		var cell := Vector2i(floori(pool.positions[i].x / CELL_SIZE), floori(pool.positions[i].y / CELL_SIZE))
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var neighbor_cell := cell + Vector2i(dx, dy)
				if not _spatial_grid.has(neighbor_cell):
					continue
				for j: int in _spatial_grid[neighbor_cell]:
					if j <= i or pool.bond_counts[j] >= pool.definitions[pool.type_ids[j]].max_bonds:
						continue
					var dist: float = pool.positions[i].distance_to(pool.positions[j])
					var target_dist: float = def_i.radius + pool.definitions[pool.type_ids[j]].radius
					var is_mineral_crystallizing: bool = (
						(def_i.type_id == ParticleDefinition.Type.STRUCTURAL or def_i.type_id == ParticleDefinition.Type.CORE_METAL)
						and pool.temperatures[i] < def_i.melting_point * 0.85
					)
					if dist <= target_dist * 1.15 and (pool.stored_energies[i] >= 1.2 or is_mineral_crystallizing):
						var init_cond: float = 0.02 if is_mineral_crystallizing else clampf(0.15 + randf_range(-0.10, 0.14), 0.05, 0.95)
						bonds.add_bond(i, j, target_dist, 8.0 if is_mineral_crystallizing else 5.0, init_cond)
						pool.bond_counts[i] += 1
						pool.bond_counts[j] += 1
						if not is_mineral_crystallizing:
							pool.stored_energies[i] -= 0.5

						var type_j: int = pool.type_ids[j]
						if (def_i.type_id == ParticleDefinition.Type.CATALYST or type_j == ParticleDefinition.Type.CATALYST) \
							and (pool.stored_energies[i] + pool.stored_energies[j]) >= 3.0:
							var parent_id: int = pool.lineage_ids[i] if pool.lineage_ids[i] > 0 else pool.lineage_ids[j]
							var parent_pol: int = pool.polarities[i] if pool.lineage_ids[i] > 0 else pool.polarities[j]

							if parent_id == 0:
								parent_id = maxi(1, randi() & 0x7FFFFFFF)
								parent_pol = -1 if randf() < 0.5 else 1
							else:
								parent_id = _mutate_dna(parent_id, 0.35)
								if randf() < 0.08:
									parent_pol = -parent_pol

							pool.lineage_ids[i] = parent_id
							pool.lineage_ids[j] = parent_id
							pool.polarities[i] = parent_pol
							pool.polarities[j] = parent_pol

							var avg_e: float = (pool.stored_energies[i] + pool.stored_energies[j]) * 0.5
							pool.stored_energies[i] = avg_e
							pool.stored_energies[j] = avg_e
						break

# ==============================================================================
# 4. 광합성(1차 생산) 및 신경 전위 가소성 학습
# ==============================================================================
func step_neural_and_plasticity(pool: ParticlePool, bonds: BondGraph, field: WorldField, dt: float) -> void:
	for i in pool.count:
		var def: ParticleDefinition = pool.definitions[pool.type_ids[i]]
		if def.photo_sensitivity > 0.0:
			var flux: float = field.get_photon_flux_at(pool.positions[i])
			pool.electric_potentials[i] += flux * def.photo_sensitivity * dt
			var abs_mult: float = _decode_dna_absorption(pool.lineage_ids[i]) if pool.lineage_ids[i] > 0 else 1.0
			pool.stored_energies[i] = minf(60.0, pool.stored_energies[i] + flux * 1.8 * abs_mult * dt)
		pool.electric_potentials[i] *= pow(0.2, dt)

	for b in bonds.get_bond_count():
		var a: int = bonds.bond_a[b]
		var c: int = bonds.bond_b[b]
		var e_diff: float = (pool.stored_energies[c] - pool.stored_energies[a]) * 0.5 * dt
		pool.stored_energies[a] += e_diff
		pool.stored_energies[c] -= e_diff

		var diff: float = pool.electric_potentials[a] - pool.electric_potentials[c]
		if absf(diff) > 0.01:
			var flow: float = diff * bonds.bond_conductances[b] * dt * 10.0
			pool.electric_potentials[a] -= flow
			pool.electric_potentials[c] += flow
			pool.temperatures[a] += absf(flow) * HEAT_LOSS_PER_IMPULSE

			var def_a: ParticleDefinition = pool.definitions[pool.type_ids[a]]
			if def_a.plasticity_rate > 0.0:
				bonds.bond_conductances[b] = clampf(
					bonds.bond_conductances[b] + absf(flow) * def_a.plasticity_rate * dt,
					0.05, 1.0
				)

# ==============================================================================
# 5. 입자 충돌, 성운 강착 발열, 유성 생식(근친 도태/잡종 강세), 포식 및 역학 적분
# ==============================================================================
func step_mechanics_and_collisions(pool: ParticlePool, bonds: BondGraph, dt: float) -> void:
	for i in pool.count:
		var cell := Vector2i(floori(pool.positions[i].x / CELL_SIZE), floori(pool.positions[i].y / CELL_SIZE))
		var rad_i: float = pool.definitions[pool.type_ids[i]].radius
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var n_cell := cell + Vector2i(dx, dy)
				if not _spatial_grid.has(n_cell):
					continue
				for j: int in _spatial_grid[n_cell]:
					if j <= i:
						continue
					var diff: Vector2 = pool.positions[j] - pool.positions[i]
					var col_dist: float = diff.length()
					var min_dist: float = rad_i + pool.definitions[pool.type_ids[j]].radius
					if col_dist > 0.001 and col_dist < min_dist:
						var push: Vector2 = (diff / col_dist) * (min_dist - col_dist) * 320.0
						pool.forces[i] -= push
						pool.forces[j] += push

						# 성운 강착 충돌 마찰열
						var rel_vel: float = (pool.velocities[i] - pool.velocities[j]).length()
						var impact_heat: float = rel_vel * 0.08 * dt
						pool.temperatures[i] += impact_heat
						pool.temperatures[j] += impact_heat

						var lin_i: int = pool.lineage_ids[i]
						var lin_j: int = pool.lineage_ids[j]
						var pol_i: int = pool.polarities[i]
						var pol_j: int = pool.polarities[j]

						if lin_i > 0 and lin_j > 0 and lin_i != lin_j:
							if pol_i != 0 and pol_j != 0 and pol_i == -pol_j \
								and pool.stored_energies[i] >= 6.0 and pool.stored_energies[j] >= 6.0:
								var diff_bits: int = _count_set_bits(lin_i ^ lin_j)
								var genetic_fitness: float = clampf(float(diff_bits) / 15.0, 0.25, 1.20)

								var child_dna: int = _mutate_dna((lin_i ^ lin_j) | (lin_i & randi()), 0.40)
								pool.lineage_ids[j] = child_dna
								pool.polarities[j] = -1 if randf() < 0.5 else 1

								pool.stored_energies[i] *= 0.55
								pool.stored_energies[j] = (pool.stored_energies[j] * 0.55) * genetic_fitness
								_inherit_best_conductance(pool, bonds, i, j)

								var birth_push: Vector2 = (diff / col_dist) * 180.0
								pool.forces[i] -= birth_push
								pool.forces[j] += birth_push
							else:
								if pool.stored_energies[i] > pool.stored_energies[j] + 1.5:
									var abs_i: float = _decode_dna_absorption(lin_i)
									var steal: float = minf(pool.stored_energies[j], 1.2 * abs_i * dt)
									pool.stored_energies[j] -= steal
									pool.stored_energies[i] += steal * 0.75
								elif pool.stored_energies[j] > pool.stored_energies[i] + 1.5:
									var abs_j: float = _decode_dna_absorption(lin_j)
									var steal: float = minf(pool.stored_energies[i], 1.2 * abs_j * dt)
									pool.stored_energies[i] -= steal
									pool.stored_energies[j] += steal * 0.75

	var b: int = bonds.get_bond_count() - 1
	while b >= 0:
		var idx_a: int = bonds.bond_a[b]
		var idx_b: int = bonds.bond_b[b]
		var def_a: ParticleDefinition = pool.definitions[pool.type_ids[idx_a]]
		var def_b: ParticleDefinition = pool.definitions[pool.type_ids[idx_b]]

		var dna_a: int = pool.lineage_ids[idx_a]
		var dna_b: int = pool.lineage_ids[idx_b]
		var active_dna: int = dna_a if dna_a > 0 else dna_b

		var motility_mult: float = _decode_dna_motility(active_dna) if active_dna > 0 else 1.0
		var heat_bonus_a: float = _decode_dna_heat_tolerance(dna_a) if dna_a > 0 else 0.0
		var heat_bonus_b: float = _decode_dna_heat_tolerance(dna_b) if dna_b > 0 else 0.0

		var signal_level: float = clampf(maxf(pool.electric_potentials[idx_a], pool.electric_potentials[idx_b]), 0.0, 1.0)
		var max_contract: float = clampf(maxf(def_a.contractility, def_b.contractility) * motility_mult, 0.0, 0.65)
		bonds.rest_lengths[b] = bonds.base_lengths[b] * (1.0 - max_contract * signal_level)

		var delta: Vector2 = pool.positions[idx_b] - pool.positions[idx_a]
		var dist: float = maxf(delta.length(), 0.001)

		if dna_a == 0 and dna_b == 0:
			bonds.bond_energies[b] -= 0.35 * dt

		if dist > bonds.base_lengths[b] * minf(def_a.break_strain, def_b.break_strain) \
			or pool.temperatures[idx_a] > (def_a.melting_point + heat_bonus_a) \
			or pool.temperatures[idx_b] > (def_b.melting_point + heat_bonus_b) \
			or bonds.bond_energies[b] <= 0.0:
			pool.bond_counts[idx_a] -= 1
			pool.bond_counts[idx_b] -= 1
			bonds.remove_bond_at(b)
			b -= 1
			continue

		var stiffness: float = minf(def_a.elastic_modulus, def_b.elastic_modulus)
		var spring_force: Vector2 = (delta / dist) * (dist - bonds.rest_lengths[b]) * stiffness
		pool.forces[idx_a] += spring_force
		pool.forces[idx_b] -= spring_force
		b -= 1

	for i in pool.count:
		var def: ParticleDefinition = pool.definitions[pool.type_ids[i]]
		pool.velocities[i] += (pool.forces[i] / def.mass) * dt
		pool.velocities[i] *= pow(0.85, dt)
		pool.positions[i] += pool.velocities[i] * dt

func _inherit_best_conductance(_pool: ParticlePool, bonds: BondGraph, parent_a: int, child_b: int) -> void:
	var best_cond: float = 0.2
	for b in bonds.get_bond_count():
		if bonds.bond_a[b] == parent_a or bonds.bond_b[b] == parent_a:
			best_cond = maxf(best_cond, bonds.bond_conductances[b])

	for b in bonds.get_bond_count():
		if bonds.bond_a[b] == child_b or bonds.bond_b[b] == child_b:
			bonds.bond_conductances[b] = maxf(bonds.bond_conductances[b], best_cond)
