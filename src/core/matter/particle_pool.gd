class_name ParticlePool
extends RefCounted

var count: int = 0
var definitions: Dictionary = {}

var type_ids: PackedInt32Array
var positions: PackedVector2Array
var velocities: PackedVector2Array
var forces: PackedVector2Array
var temperatures: PackedFloat32Array
var electric_potentials: PackedFloat32Array
var stored_energies: PackedFloat32Array
var lineage_ids: PackedInt32Array
var polarities: PackedInt32Array # -1 = 음극(陰), 0 = 중성(무성), 1 = 양극(陽)
var bond_counts: PackedInt32Array

func initialize(total_particles: int, particle_defs: Dictionary) -> void:
	count = total_particles
	definitions = particle_defs

	type_ids.resize(count)
	positions.resize(count)
	velocities.resize(count)
	forces.resize(count)
	temperatures.resize(count)
	electric_potentials.resize(count)
	stored_energies.resize(count)
	lineage_ids.resize(count)
	polarities.resize(count)
	bond_counts.resize(count)

	type_ids.fill(0)
	positions.fill(Vector2.ZERO)
	velocities.fill(Vector2.ZERO)
	forces.fill(Vector2.ZERO)
	temperatures.fill(300.0)
	electric_potentials.fill(0.0)
	stored_energies.fill(10.0)
	lineage_ids.fill(0)
	polarities.fill(0)
	bond_counts.fill(0)

func get_total_mass() -> float:
	var total: float = 0.0
	for i in count:
		var def: ParticleDefinition = definitions[type_ids[i]]
		total += def.mass
	return total

func get_total_energy() -> float:
	var total: float = 0.0
	for i in count:
		var def: ParticleDefinition = definitions[type_ids[i]]
		var kinetic: float = 0.5 * def.mass * velocities[i].length_squared()
		var thermal: float = def.mass * temperatures[i]
		total += kinetic + thermal + stored_energies[i]
	return total
