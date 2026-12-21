class_name SimulationEngine
extends RefCounted

var pool: ParticlePool
var bonds: BondGraph
var field: WorldField
var solver: PhysicsSolver

var current_tick: int = 0
var initial_total_mass: float = 0.0
var initial_total_energy: float = 0.0

func _init() -> void:
	pool = ParticlePool.new()
	bonds = BondGraph.new()
	field = WorldField.new()
	solver = PhysicsSolver.new()

func initialize_cosmos(seed_value: int, total_particles: int, element_ratios: Dictionary = {}) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var defs: Dictionary = ParticleCatalog.create_default_definitions()
	pool.initialize(total_particles, defs)
	bonds = BondGraph.new()
	current_tick = 0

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
		var dist: float = rng.randf_range(10.0, field.world_radius * 0.90)
		var pos := Vector2(cos(angle), sin(angle)) * dist
		pool.positions[i] = pos

		var tangent := Vector2(-sin(angle), cos(angle))
		var orbital_speed: float = sqrt(1400.0 / maxf(dist, 20.0)) * 8.0
		pool.velocities[i] = tangent * orbital_speed

		pool.temperatures[i] = rng.randf_range(150.0, 240.0)
		pool.stored_energies[i] = rng.randf_range(8.0, 22.0)

	field.update_center_of_mass(pool)
	initial_total_mass = pool.get_total_mass()
	initial_total_energy = pool.get_total_energy()

func advance_ticks(tick_count: int, dt: float = 0.0166) -> void:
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
