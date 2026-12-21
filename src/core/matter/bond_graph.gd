# res://src/core/matter/bond_graph.gd
class_name BondGraph
extends RefCounted

var bond_a: PackedInt32Array
var bond_b: PackedInt32Array
var rest_lengths: PackedFloat32Array
var base_lengths: PackedFloat32Array
var bond_energies: PackedFloat32Array
var bond_conductances: PackedFloat32Array # 신경 전도율 (학습 가중치 & 후대 DNA 전사 대상)


func get_bond_count() -> int:
	return bond_a.size()


func add_bond(idx_a: int, idx_b: int, length: float, energy: float, conductance: float = 0.1) -> int:
	bond_a.append(idx_a)
	bond_b.append(idx_b)
	base_lengths.append(length)
	rest_lengths.append(length)
	bond_energies.append(energy)
	bond_conductances.append(conductance)
	return bond_a.size() - 1


func remove_bond_at(bond_idx: int) -> void:
	var last: int = bond_a.size() - 1
	if bond_idx != last:
		bond_a[bond_idx] = bond_a[last]
		bond_b[bond_idx] = bond_b[last]
		base_lengths[bond_idx] = base_lengths[last]
		rest_lengths[bond_idx] = rest_lengths[last]
		bond_energies[bond_idx] = bond_energies[last]
		bond_conductances[bond_idx] = bond_conductances[last]

	bond_a.resize(last)
	bond_b.resize(last)
	base_lengths.resize(last)
	rest_lengths.resize(last)
	bond_energies.resize(last)
	bond_conductances.resize(last)
