class_name NeuralPort
extends RefCounted

var player_id: int = 0
var bound_lineage_id: int = 0
var anchor_particle_idx: int = -1
var generation_count: int = 1
var has_active_link: bool = false

func bind_random_living_cluster(pool: ParticlePool) -> bool:
	var candidates: Array[int] = []
	for i in pool.count:
		if pool.lineage_ids[i] > 0 and pool.bond_counts[i] > 0:
			candidates.append(i)

	if candidates.is_empty():
		has_active_link = false
		anchor_particle_idx = -1
		return false

	var chosen: int = candidates[randi() % candidates.size()]
	anchor_particle_idx = chosen
	bound_lineage_id = pool.lineage_ids[chosen]
	generation_count = 1
	has_active_link = true
	return true

func check_and_transfer_lineage(pool: ParticlePool) -> String:
	if not has_active_link:
		return "DISCONNECTED"

	if anchor_particle_idx >= 0 and anchor_particle_idx < pool.count:
		if pool.lineage_ids[anchor_particle_idx] == bound_lineage_id and pool.bond_counts[anchor_particle_idx] > 0:
			return "ALIVE"

	for i in pool.count:
		if i != anchor_particle_idx and pool.lineage_ids[i] == bound_lineage_id and pool.bond_counts[i] > 0:
			anchor_particle_idx = i
			generation_count += 1
			return "TRANSFERRED_TO_DESCENDANT"

	has_active_link = false
	anchor_particle_idx = -1
	return "EXTINCT"

func read_sensory_bundle(pool: ParticlePool, bonds: BondGraph) -> Dictionary:
	if not has_active_link or anchor_particle_idx < 0:
		return {"connected": false}

	var center: Vector2 = pool.positions[anchor_particle_idx]
	var sense_radius: float = 260.0

	var local_positions := PackedVector2Array()
	var local_types := PackedInt32Array()
	var local_lineages := PackedInt32Array()
	var local_polarities := PackedInt32Array()
	var total_photo_signal: float = 0.0
	var cluster_size: int = 0
	var total_cluster_energy: float = 0.0
	var avg_conductance: float = 0.0
	var cond_samples: int = 0

	for i in pool.count:
		var offset: Vector2 = pool.positions[i] - center
		if offset.length() <= sense_radius:
			local_positions.append(offset)
			local_types.append(pool.type_ids[i])
			local_lineages.append(pool.lineage_ids[i])
			local_polarities.append(pool.polarities[i])

		if pool.lineage_ids[i] == bound_lineage_id:
			cluster_size += 1
			total_cluster_energy += pool.stored_energies[i]
			if pool.type_ids[i] == ParticleDefinition.Type.PHOTOSENSITIVE:
				total_photo_signal += pool.electric_potentials[i]

	for b in bonds.get_bond_count():
		var a: int = bonds.bond_a[b]
		if pool.lineage_ids[a] == bound_lineage_id:
			avg_conductance += bonds.bond_conductances[b]
			cond_samples += 1

	if cond_samples > 0:
		avg_conductance /= float(cond_samples)

	var avg_energy: float = total_cluster_energy / float(maxi(cluster_size, 1))
	var my_pol: int = pool.polarities[anchor_particle_idx]

	# 32비트 DNA 형질 해독 (PhysicsSolver와 100% 동일한 수학적 해석)
	var dna: int = bound_lineage_id
	var trait_meta: float = lerpf(0.55, 1.45, float(dna & 0xFF) / 255.0)
	var trait_motility: float = lerpf(0.65, 1.55, float((dna >> 8) & 0xFF) / 255.0)
	var trait_heat: float = lerpf(-100.0, 280.0, float((dna >> 16) & 0xFF) / 255.0)
	var trait_absorb: float = lerpf(0.65, 1.45, float((dna >> 24) & 0x7F) / 127.0)

	return {
		"connected": true,
		"lineage_id": bound_lineage_id,
		"polarity": my_pol,
		"generation": generation_count,
		"cluster_size": cluster_size,
		"total_energy": total_cluster_energy,
		"avg_energy": avg_energy,
		"temperature": pool.temperatures[anchor_particle_idx],
		"photo_signal": total_photo_signal,
		"dna_conductance": avg_conductance,
		"trait_metabolism": trait_meta,
		"trait_motility": trait_motility,
		"trait_heat_bonus": trait_heat,
		"trait_absorption": trait_absorb,
		"local_positions": local_positions,
		"local_types": local_types,
		"local_lineages": local_lineages,
		"local_polarities": local_polarities
	}

func inject_motor_impulse(pool: ParticlePool, direction: Vector2, strength: float) -> void:
	if not has_active_link or anchor_particle_idx < 0 or direction.length_squared() < 0.01:
		return

	var center: Vector2 = pool.positions[anchor_particle_idx]
	var dir_norm: Vector2 = direction.normalized()

	for i in pool.count:
		if pool.lineage_ids[i] != bound_lineage_id:
			continue
		var rel: Vector2 = pool.positions[i] - center
		if rel.length() > 120.0:
			continue

		var alignment: float = maxf(0.2, rel.normalized().dot(dir_norm) + 0.5)
		pool.electric_potentials[i] += strength * alignment * 0.35
