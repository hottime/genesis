class_name ParticleCatalog
extends RefCounted

static func create_default_definitions() -> Dictionary:
	var defs: Dictionary = {}

	# 0. STRUCTURAL (규소/탄소 기반 암석 및 생체 골격)
	var d_struct := ParticleDefinition.new()
	d_struct.type_id = ParticleDefinition.Type.STRUCTURAL
	d_struct.display_name = "Structural (Silicate/Carbon)"
	d_struct.color = Color(0.55, 0.52, 0.50)
	d_struct.mass = 2.0
	d_struct.radius = 4.0
	d_struct.max_bonds = 4
	d_struct.elastic_modulus = 180.0
	d_struct.melting_point = 1400.0
	d_struct.thermal_conductivity = 0.12
	defs[d_struct.type_id] = d_struct

	# 1. ENERGY (고에너지 저장 및 대사 연료 입자)
	var d_energy := ParticleDefinition.new()
	d_energy.type_id = ParticleDefinition.Type.ENERGY
	d_energy.display_name = "Energy Carrier (Hydrocarbon/ATP)"
	d_energy.color = Color(0.95, 0.75, 0.15)
	d_energy.mass = 1.1
	d_energy.radius = 3.5
	d_energy.max_bonds = 2
	d_energy.elastic_modulus = 90.0
	d_energy.melting_point = 650.0
	d_energy.thermal_conductivity = 0.18
	defs[d_energy.type_id] = d_energy

	# 2. CATALYST (자기촉매 복제 및 DNA 사슬 형성 입자)
	var d_cat := ParticleDefinition.new()
	d_cat.type_id = ParticleDefinition.Type.CATALYST
	d_cat.display_name = "Catalyst (Replicator/Enzyme)"
	d_cat.color = Color(0.25, 0.85, 0.45)
	d_cat.mass = 1.4
	d_cat.radius = 3.8
	d_cat.max_bonds = 4
	d_cat.elastic_modulus = 110.0
	d_cat.melting_point = 420.0
	d_cat.thermal_conductivity = 0.20
	defs[d_cat.type_id] = d_cat

	# 3. PHOTOSENSITIVE (광자 충돌 시 전위를 생성하는 원시 시각 입자)
	var d_photo := ParticleDefinition.new()
	d_photo.type_id = ParticleDefinition.Type.PHOTOSENSITIVE
	d_photo.display_name = "Photosensitive (Retinal/Chlorophyll)"
	d_photo.color = Color(0.20, 0.90, 0.95)
	d_photo.mass = 1.2
	d_photo.radius = 3.6
	d_photo.max_bonds = 3
	d_photo.elastic_modulus = 100.0
	d_photo.melting_point = 450.0
	d_photo.photo_sensitivity = 2.5
	defs[d_photo.type_id] = d_photo

	# 4. CONTRACTILE (전위를 받으면 수축하는 원시 근육 입자)
	var d_contract := ParticleDefinition.new()
	d_contract.type_id = ParticleDefinition.Type.CONTRACTILE
	d_contract.display_name = "Contractile (Myosin Fiber)"
	d_contract.color = Color(0.90, 0.28, 0.35)
	d_contract.mass = 1.5
	d_contract.radius = 3.8
	d_contract.max_bonds = 3
	d_contract.elastic_modulus = 140.0
	d_contract.melting_point = 450.0
	d_contract.contractility = 0.38
	defs[d_contract.type_id] = d_contract

	# 5. NEURAL (전위 전달 및 시냅스 가소성 각인 입자)
	var d_neural := ParticleDefinition.new()
	d_neural.type_id = ParticleDefinition.Type.NEURAL
	d_neural.display_name = "Neural (Axon/Synapse)"
	d_neural.color = Color(0.85, 0.45, 0.98)
	d_neural.mass = 1.0
	d_neural.radius = 3.2
	d_neural.max_bonds = 6
	d_neural.elastic_modulus = 85.0
	d_neural.melting_point = 410.0
	d_neural.plasticity_rate = 0.15
	defs[d_neural.type_id] = d_neural

	# 6. FLUID (열전도와 순환이 활발한 수권/기권 매질)
	var d_fluid := ParticleDefinition.new()
	d_fluid.type_id = ParticleDefinition.Type.FLUID
	d_fluid.display_name = "Fluid Medium (Water/Atmosphere)"
	d_fluid.mass = 0.8
	d_fluid.radius = 3.5
	d_fluid.max_bonds = 1
	d_fluid.elastic_modulus = 40.0
	d_fluid.melting_point = 273.0
	d_fluid.boiling_point = 373.0
	d_fluid.thermal_conductivity = 0.45
	defs[d_fluid.type_id] = d_fluid

	# 7. CORE_METAL (철/니켈/방사성 중금속 -> 중심으로 가라앉아 스스로 핵 형성)
	var d_metal := ParticleDefinition.new()
	d_metal.type_id = ParticleDefinition.Type.CORE_METAL
	d_metal.display_name = "Core Metal (Iron/Nickel/Isotope)"
	d_metal.color = Color(0.85, 0.42, 0.22)
	d_metal.mass = 4.8
	d_metal.radius = 4.2
	d_metal.max_bonds = 6
	d_metal.elastic_modulus = 240.0
	d_metal.melting_point = 1800.0
	d_metal.thermal_conductivity = 0.35
	defs[d_metal.type_id] = d_metal

	return defs
