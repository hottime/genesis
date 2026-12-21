class_name SimulationEngine
extends RefCounted

var pool: ParticlePool
var bonds: BondGraph
var field: WorldField
var solver: PhysicsSolver

var use_gpu: bool = true
var gpu_solver = null

var current_tick: int = 0
var initial_total_mass: float = 0.0
var initial_total_energy: float = 0.0

func _init() -> void:
	pool = ParticlePool.new()
	bonds = BondGraph.new()
	field = WorldField.new()
	solver = PhysicsSolver.new()
	if use_gpu and ResourceLoader.exists("res://src/core/gpu/gpu_physics_solver.gd"):
		var gpu_script = load("res://src/core/gpu/gpu_physics_solver.gd")
		if gpu_script != null:
			gpu_solver = gpu_script.new()

func initialize_cosmos(seed_value: int, total_particles: int, element_ratios: Dictionary = {}) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var defs: Dictionary = ParticleCatalog.create_default_definitions()
	pool.initialize(total_particles, defs)
	bonds = BondGraph.new()
	current_tick = 0
	field.world_radius = 1400.0

	var ratios: Dictionary = {
		ParticleDefinition.Type.CORE_METAL: 0.12,
		ParticleDefinition.Type.STRUCTURAL: 0.34,
		ParticleDefinition.Type.FLUID: 0.24,
		ParticleDefinition.Type.ENERGY: 0.12,
		ParticleDefinition.Type.CATALYST: 0.06,
		ParticleDefinition.Type.PHOTOSENSITIVE: 0.04,
		ParticleDefinition.Type.CONTRACTILE: 0.04,
		ParticleDefinition.Type.NEURAL: 0.04
	}
	for k in element_ratios.keys():
		ratios[k] = element_ratios[k]

	var cumulative_types: Array[int] = []
	var cumulative_weights := PackedFloat32Array()
	var acc: float = 0.0
	for type_id: int in ratios.keys():
		acc += float(ratios[type_id])
		cumulative_types.append(type_id)
		cumulative_weights.append(acc)

	for i in total_particles:
		var roll: float = rng.randf() * acc
		var chosen_type: int = ParticleDefinition.Type.STRUCTURAL
		for idx in cumulative_weights.size():
			if roll <= cumulative_weights[idx]:
				chosen_type = cumulative_types[idx]
				break

		pool.type_ids[i] = chosen_type

		var angle: float = rng.randf() * TAU
		var dist: float = rng.randf_range(15.0, 520.0)
		pool.positions[i] = Vector2(cos(angle), sin(angle)) * dist
		var tangent := Vector2(-sin(angle), cos(angle))
		var orbital_speed: float = sqrt(2800.0 / maxf(dist, 25.0)) * 5.5
		pool.velocities[i] = tangent * orbital_speed

		pool.temperatures[i] = rng.randf_range(160.0, 250.0)
		pool.stored_energies[i] = rng.randf_range(10.0, 25.0)

	field.update_center_of_mass(pool)
	initial_total_mass = pool.get_total_mass()
	initial_total_energy = pool.get_total_energy()
	if gpu_solver != null:
		gpu_solver.mark_dirty()

## 외부 우주에서 얼음(물)·유기물·광물 운석 물질 유입 (본 행성 성장 및 환경 조성)
func inject_meteor_matter(added_count: int = 400) -> void:
	var old_count: int = pool.count
	var new_count: int = old_count + added_count

	pool.count = new_count
	pool.type_ids.resize(new_count)
	pool.positions.resize(new_count)
	pool.velocities.resize(new_count)
	pool.forces.resize(new_count)
	pool.temperatures.resize(new_count)
	pool.electric_potentials.resize(new_count)
	pool.stored_energies.resize(new_count)
	pool.lineage_ids.resize(new_count)
	pool.polarities.resize(new_count)
	pool.bond_counts.resize(new_count)

	var impact_angle: float = randf() * TAU
	var spawn_center: Vector2 = field.center_of_mass + Vector2(cos(impact_angle), sin(impact_angle)) * 480.0
	var inward_vel: Vector2 = -Vector2(cos(impact_angle), sin(impact_angle)) * 165.0

	for i in range(old_count, new_count):
		var r: float = randf()
		if r < 0.50:
			pool.type_ids[i] = ParticleDefinition.Type.FLUID
		elif r < 0.75:
			pool.type_ids[i] = ParticleDefinition.Type.ENERGY
		elif r < 0.90:
			pool.type_ids[i] = ParticleDefinition.Type.CATALYST
		else:
			pool.type_ids[i] = ParticleDefinition.Type.STRUCTURAL

		pool.positions[i] = spawn_center + Vector2(randf_range(-35.0, 35.0), randf_range(-35.0, 35.0))
		pool.velocities[i] = inward_vel + Vector2(randf_range(-15.0, 15.0), randf_range(-15.0, 15.0))
		pool.forces[i] = Vector2.ZERO
		pool.temperatures[i] = 180.0
		pool.stored_energies[i] = 20.0
		pool.electric_potentials[i] = 0.0
		pool.lineage_ids[i] = 0
		pool.polarities[i] = 0
		pool.bond_counts[i] = 0

	field.update_center_of_mass(pool)
	initial_total_mass = pool.get_total_mass()
	initial_total_energy = pool.get_total_energy()
	if gpu_solver != null:
		gpu_solver.mark_dirty()

func advance_ticks(tick_count: int, dt: float = 0.0166) -> void:
	if use_gpu and gpu_solver != null and gpu_solver.is_gpu_ready:
		gpu_solver.step_burst(pool, field, tick_count, dt)
		current_tick += tick_count
	else:
		for _t in tick_count:
			solver.step(pool, bonds, field, dt)
			current_tick += 1

func verify_conservation() -> Dictionary:
	var current_mass: float = pool.get_total_mass()
	var current_energy: float = pool.get_total_energy()
	var mass_error: float = absf(current_mass - initial_total_mass) / maxf(initial_total_mass, 0.001)

	var living_particles: int = 0
	var unique_lineages: Dictionary = {}
	for i in pool.count:
		if pool.lineage_ids[i] > 0:
			living_particles += 1
			unique_lineages[pool.lineage_ids[i]] = true

	return {
		"tick": current_tick,
		"total_particles": pool.count,
		"total_bonds": bonds.get_bond_count(),
		"mass_error_ratio": mass_error,
		"current_energy": current_energy,
		"living_particles": living_particles,
		"species_count": unique_lineages.size()
	}

func export_snapshot() -> PackedByteArray:
	var state: Dictionary = {
		"tick": current_tick,
		"count": pool.count,
		"type_ids": pool.type_ids,
		"positions": pool.positions,
		"velocities": pool.velocities,
		"temperatures": pool.temperatures,
		"electric_potentials": pool.electric_potentials,
		"stored_energies": pool.stored_energies,
		"lineage_ids": pool.lineage_ids,
		"polarities": pool.polarities,
		"bond_counts": pool.bond_counts,
		"bond_a": bonds.bond_a,
		"bond_b": bonds.bond_b,
		"base_lengths": bonds.base_lengths,
		"rest_lengths": bonds.rest_lengths,
		"bond_energies": bonds.bond_energies,
		"bond_conductances": bonds.bond_conductances
	}
	return var_to_bytes(state)

func import_snapshot(data: PackedByteArray) -> void:
	var state: Dictionary = bytes_to_var(data)
	if state.is_empty():
		return

	var defs: Dictionary = ParticleCatalog.create_default_definitions()
	pool.initialize(int(state["count"]), defs)
	current_tick = int(state["tick"])

	pool.type_ids = state["type_ids"]
	pool.positions = state["positions"]
	pool.velocities = state["velocities"]
	pool.temperatures = state["temperatures"]
	pool.electric_potentials = state["electric_potentials"]
	pool.stored_energies = state["stored_energies"]
	pool.lineage_ids = state["lineage_ids"]
	if state.has("polarities"):
		pool.polarities = state["polarities"]
	pool.bond_counts = state["bond_counts"]

	bonds = BondGraph.new()
	bonds.bond_a = state["bond_a"]
	bonds.bond_b = state["bond_b"]
	bonds.base_lengths = state["base_lengths"]
	bonds.rest_lengths = state["rest_lengths"]
	bonds.bond_energies = state["bond_energies"]
	bonds.bond_conductances = state["bond_conductances"]
	field.update_center_of_mass(pool)
	if gpu_solver != null:
		gpu_solver.mark_dirty()

func shutdown() -> void:
	if gpu_solver != null and gpu_solver.has_method("shutdown"):
		gpu_solver.shutdown()