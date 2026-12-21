#[compute]
#version 450

layout(local_size_x = 128, local_size_y = 1, local_size_z = 1) in;

struct Particle {
	vec2 pos;
	vec2 vel;
	vec2 force;
	float temp;
	float energy;
	int type_id;
	int lineage_id;
	int polarity;
	float potential;
	float mass;
	float radius;
	float melt_point;
	float boil_point;
};

layout(set = 0, binding = 0, std430) buffer BufferA {
	Particle in_p[];
};

layout(set = 0, binding = 1, std430) buffer BufferB {
	Particle out_p[];
};

layout(set = 0, binding = 2, std140) uniform SimParams {
	vec4 com_mass_grav;
	vec4 solar_dt_count;
} params;

layout(set = 0, binding = 3, std430) buffer GridCounts {
	uint cell_counts[];
};

layout(set = 0, binding = 4, std430) buffer GridIndices {
	uint cell_indices[];
};

const int GRID_DIM = 128;
const float CELL_SIZE = 36.0;
const uint MAX_PER_CELL = 64u;

float decode_absorption(int dna) {
	int gene = (dna >> 24) & 0x7F;
	return mix(0.65, 1.45, float(gene) / 127.0);
}

float decode_motility(int dna) {
	int gene = (dna >> 8) & 0xFF;
	return mix(0.65, 1.55, float(gene) / 255.0);
}

uint hash_rng(uint seed) {
	seed ^= seed << 13u;
	seed ^= seed >> 17u;
	seed ^= seed << 5u;
	return seed;
}

int mutate_dna(int dna, uint rng_state) {
	int mutated = dna;
	uint r1 = hash_rng(rng_state);
	if ((r1 & 0xFFu) < 90u) {
		uint bit_pos = r1 % 31u;
		mutated ^= (1 << bit_pos);
	}
	return max(1, mutated & 0x7FFFFFFF);
}

void main() {
	uint i = gl_GlobalInvocationID.x;
	uint total_count = uint(params.solar_dt_count.w + 0.5);
	if (i >= total_count) {
		return;
	}

	Particle p = in_p[i];
	if (p.potential < -500.0) {
		out_p[i] = p;
		return;
	}

	vec2 com = params.com_mass_grav.xy;
	float total_mass = params.com_mass_grav.z;
	float grav_const = params.com_mass_grav.w;
	float dt = params.solar_dt_count.z;

	vec2 to_com = com - p.pos;
	float dist_com = max(length(to_com), 20.0);
	float accel = clamp((total_mass * grav_const) / max(dist_com * 0.08, 15.0), 12.0, 120.0);
	vec2 grav_force = (to_com / dist_com) * accel * p.mass;

	vec2 up_dir = (dist_com > 0.01) ? (-to_com / dist_com) : vec2(0.0, -1.0);
	if (p.temp > 320.0) {
		float buoyancy = clamp((p.temp - 320.0) / 1100.0, 0.0, 1.6);
		if (p.temp > p.boil_point) buoyancy *= 1.5;
		else if (p.temp > p.melt_point) buoyancy *= 1.2;
		grav_force += up_dir * (length(grav_force) * buoyancy);
	}

	vec2 total_force = grav_force;
	float delta_temp = 0.0;
	float delta_energy = 0.0;
	int next_lineage = p.lineage_id;
	int next_polarity = p.polarity;

	int base_cx = clamp(int(floor(p.pos.x / CELL_SIZE)) + 64, 0, GRID_DIM - 1);
	int base_cy = clamp(int(floor(p.pos.y / CELL_SIZE)) + 64, 0, GRID_DIM - 1);

	for (int dy = -1; dy <= 1; dy++) {
		int ny = base_cy + dy;
		if (ny < 0 || ny >= GRID_DIM) continue;
		for (int dx = -1; dx <= 1; dx++) {
			int nx = base_cx + dx;
			if (nx < 0 || nx >= GRID_DIM) continue;

			uint cell_id = uint(ny * GRID_DIM + nx);
			uint count_in_cell = min(cell_counts[cell_id], MAX_PER_CELL);

			for (uint s = 0u; s < count_in_cell; s++) {
				uint j = cell_indices[cell_id * MAX_PER_CELL + s];
				if (i == j) continue;
				Particle q = in_p[j];
				if (q.potential < -500.0) continue;

				vec2 diff = q.pos - p.pos;
				float d_sq = dot(diff, diff);
				float min_dist = p.radius + q.radius;

				if (d_sq < 256.0) {
					delta_temp += (q.temp - p.temp) * 0.05 * dt;
				}

				if (p.lineage_id > 0 && p.lineage_id == q.lineage_id && d_sq > (min_dist * min_dist) && d_sq < (min_dist * min_dist * 4.8)) {
					float d_bond = sqrt(d_sq);
					vec2 dir_bond = diff / d_bond;
					float mot = decode_motility(p.lineage_id);
					float contract_ratio = (p.type_id == 4 || q.type_id == 4) ? (0.35 * mot * clamp(p.potential, 0.0, 1.0)) : 0.0;
					float rest_len = (min_dist * 1.15) * (1.0 - contract_ratio);
					total_force += dir_bond * (d_bond - rest_len) * 35.0;
				}

				if (p.lineage_id == 0 && (p.type_id == 0 || p.type_id == 7) && p.type_id == q.type_id && p.temp < p.melt_point * 0.8) {
					if (d_sq > (min_dist * min_dist) && d_sq < (min_dist * min_dist * 2.5)) {
						float d_rock = sqrt(d_sq);
						total_force += (diff / d_rock) * (d_rock - min_dist * 1.05) * 25.0;
					}
				}

				if (d_sq > 0.0001 && d_sq < (min_dist * min_dist)) {
					float d = sqrt(d_sq);
					vec2 dir = diff / d;
					total_force -= dir * (min_dist - d) * 140.0;

					float rel_vel = length(p.vel - q.vel);
					delta_temp += rel_vel * 0.04 * dt;

					if (p.lineage_id > 0 && q.lineage_id > 0 && p.lineage_id != q.lineage_id) {
						if (p.polarity != 0 && q.polarity != 0 && p.polarity == -q.polarity
							&& p.energy >= 6.0 && q.energy >= 6.0) {
							int diff_bits = bitCount(uint(p.lineage_id ^ q.lineage_id));
							float fitness = clamp(float(diff_bits) / 15.0, 0.25, 1.20);

							if (i > j) {
								uint seed = i * 747796405u + j * 2891336453u + uint(abs(p.temp) * 100.0);
								next_lineage = mutate_dna((p.lineage_id ^ q.lineage_id) | (p.lineage_id & int(seed)), seed);
								next_polarity = ((hash_rng(seed) & 1u) == 0u) ? -1 : 1;
								delta_energy -= p.energy * (1.0 - 0.55 * fitness);
								total_force += dir * 120.0;
							} else {
								delta_energy -= p.energy * 0.45;
								total_force -= dir * 120.0;
							}
						} else {
							if (p.energy > q.energy + 1.5) {
								float abs_p = decode_absorption(p.lineage_id);
								float steal = min(q.energy, 1.2 * abs_p * dt);
								delta_energy += steal * 0.75;
							} else if (q.energy > p.energy + 1.5) {
								float abs_q = decode_absorption(q.lineage_id);
								float steal = min(p.energy, 1.2 * abs_q * dt);
								delta_energy -= steal;
							}
						}
					}

					if ((p.type_id == 2 || q.type_id == 2) && (p.energy + q.energy) >= 3.0 && p.temp < p.melt_point) {
						if (next_lineage == 0) {
							if (q.lineage_id > 0) {
								uint seed = i * 1664525u + j * 1013904223u;
								next_lineage = mutate_dna(q.lineage_id, seed);
								next_polarity = q.polarity;
							} else if (i > j) {
								uint seed = i * 2654435761u + uint(abs(p.pos.x) * 10.0);
								next_lineage = max(1, int(hash_rng(seed) & 0x7FFFFFFFu));
								next_polarity = ((hash_rng(seed + 1u) & 1u) == 0u) ? -1 : 1;
							}
						}
					}
				}
			}
		}
	}

	float f_len = length(total_force);
	if (f_len > 1500.0) {
		total_force = (total_force / f_len) * 1500.0;
	}

	p.force = total_force;
	p.temp = max(3.0, p.temp + delta_temp);
	p.energy = max(0.0, p.energy + delta_energy);
	p.lineage_id = next_lineage;
	p.polarity = next_polarity;
	out_p[i] = p;
}
