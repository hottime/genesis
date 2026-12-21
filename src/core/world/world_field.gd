class_name WorldField
extends RefCounted

var world_radius: float = 1400.0
var escape_radius: float = 850.0
var center_of_mass: Vector2 = Vector2.ZERO
var total_system_mass: float = 1000.0
var escaped_particle_count: int = 0
var gravity_constant: float = 0.018
var solar_angle: float = -PI * 0.5
var solar_intensity: float = 1.6

func step_rotation(dt: float) -> void:
	solar_angle = wrapf(solar_angle + 0.15 * dt, 0.0, TAU)

func update_center_of_mass(pool: ParticlePool) -> void:
	var weighted_sum := Vector2.ZERO
	var mass_sum: float = 0.0
	var escaped: int = 0
	for i in pool.count:
		if pool.electric_potentials[i] < -500.0:
			escaped += 1
			continue
		var m: float = pool.definitions[pool.type_ids[i]].mass
		weighted_sum += pool.positions[i] * m
		mass_sum += m
	escaped_particle_count = escaped
	if mass_sum > 0.001:
		center_of_mass = weighted_sum / mass_sum
		total_system_mass = mass_sum

func get_gravity_at(pos: Vector2) -> Vector2:
	var to_com: Vector2 = center_of_mass - pos
	var dist: float = maxf(to_com.length(), 20.0)
	var accel: float = clampf((total_system_mass * gravity_constant) / maxf(dist * 0.08, 15.0), 12.0, 120.0)
	return (to_com / dist) * accel

func get_photon_flux_at(pos: Vector2) -> float:
	var dist_from_com: float = pos.distance_to(center_of_mass)
	var depth_factor: float = clampf((dist_from_com - 140.0) / 420.0, 0.15, 1.0)
	var solar_dir := Vector2(cos(solar_angle), sin(solar_angle))
	var angle_factor: float = maxf(0.0, (pos - center_of_mass).normalized().dot(solar_dir))
	return solar_intensity * depth_factor * (0.45 + 0.55 * angle_factor)
