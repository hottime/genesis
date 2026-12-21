class_name ParticleDefinition
extends Resource

enum Type {
	STRUCTURAL = 0,
	ENERGY = 1,
	CATALYST = 2,
	PHOTOSENSITIVE = 3,
	CONTRACTILE = 4,
	NEURAL = 5,
	FLUID = 6,
	CORE_METAL = 7
}

@export var type_id: int = Type.STRUCTURAL
@export var display_name: String = "Element"
@export var color: Color = Color.WHITE

@export_group("불변 물리 상수")
@export var mass: float = 1.0
@export var radius: float = 4.0
@export var max_bonds: int = 4
@export var elastic_modulus: float = 120.0
@export var break_strain: float = 2.5

@export_group("열역학 상수")
@export var melting_point: float = 800.0
@export var boiling_point: float = 2200.0
@export var thermal_conductivity: float = 0.15

@export_group("생화학 및 신경 상수")
@export var photo_sensitivity: float = 0.0
@export var contractility: float = 0.0
@export var plasticity_rate: float = 0.0
